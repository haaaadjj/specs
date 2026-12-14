import CryptoKit
import Darwin
import Foundation
import Security
import SpecsCore

private extension Data {
    var url64: String {
        base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    init(url64 text: String) throws {
        var base = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        base += String(repeating: "=", count: (4 - base.count % 4) % 4)
        guard let data = Data(base64Encoded: base) else { throw ProviderFailure.unauthorized }
        self = data
    }
}

private struct Loopback {
    let fd: Int32
    let port: UInt16

    init() throws {
        let socket = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        guard socket >= 0 else { throw ProviderFailure.unavailable }
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        var size = socklen_t(address.sin_len)
        let ready = withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(socket, $0, size) == 0 && listen(socket, 4) == 0 && getsockname(socket, $0, &size) == 0
            }
        }
        guard ready else { close(socket); throw ProviderFailure.unavailable }
        fd = socket
        port = UInt16(bigEndian: address.sin_port)
    }

    func receive(state: String) throws -> [String: String] {
        let end = Date().addingTimeInterval(180)
        while Date() < end {
            try Task.checkCancellation()
            var poller = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            guard poll(&poller, 1, 300) > 0 else { continue }
            let connection = accept(fd, nil, nil)
            guard connection >= 0 else { continue }
            defer { close(connection) }
            var timeout = timeval(tv_sec: 2, tv_usec: 0)
            _ = setsockopt(connection, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
            var flag: Int32 = 1
            _ = setsockopt(connection, SOL_SOCKET, SO_NOSIGPIPE, &flag, 4)
            var bytes = [UInt8](repeating: 0, count: 16384)
            var count = 0
            while count < bytes.count {
                let n = bytes.withUnsafeMutableBytes { recv(connection, $0.baseAddress!.advanced(by: count), $0.count - count, 0) }
                if n <= 0 { break }
                count += n
                if bytes.prefix(count).contains(10) { break }
            }
            let line = String(decoding: bytes.prefix(count), as: UTF8.self).split(separator: " ", maxSplits: 2)
            guard line.count == 3, line[0] == "GET", let parts = URLComponents(string: String(line[1])),
                  parts.path == "/auth/callback" else { continue }
            var result: [String: String] = [:]
            for item in parts.queryItems ?? [] {
                guard result[item.name] == nil else { throw ProviderFailure.unauthorized }
                result[item.name] = item.value
            }
            guard result["state"] == state else { continue }
            let reply = "HTTP/1.1 200 OK\r\nCache-Control: no-store\r\nContent-Type: text/plain\r\nConnection: close\r\n\r\nReturn to specs to check the connection."
            _ = reply.withCString { send(connection, $0, strlen($0), 0) }
            return result
        }
        throw ProviderFailure.timeout
    }
}

public actor AccountSession {
    public static let shared = AccountSession()
    private let issuer = "https://auth.openai.com"
    private let resource = "https://api.openai.com/v1"
    private var active = Set<String>()

    private struct Tokens: Codable {
        let subject: String
        let identity: String
        let access: String
        let refresh: String
        let expires: Date
        let scope: String
    }

    private func tokens(_ profile: ModelProfile) async throws -> Tokens? {
        guard let key = try await ProviderKeys.shared.read(profile), let data = Data(base64Encoded: key) else { return nil }
        return try JSONDecoder().decode(Tokens.self, from: data)
    }

    private func call(_ endpoint: String, fields: [String: String]? = nil, json: Bool = false) async throws -> [String: Any] {
        guard let url = URL(string: endpoint), url.scheme == "https",
              url.host == "auth.openai.com" || endpoint == "https://openrouter.ai/api/v1/auth/keys"
        else { throw ProviderFailure.destination }
        var request = URLRequest(url: url)
        if let fields {
            request.httpMethod = "POST"
            request.setValue(json ? "application/json" : "application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            if json { request.httpBody = try JSONEncoder().encode(fields) }
            else {
                let pairs = fields.map { key, value in key + "=" + (value.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "") }
                request.httpBody = Data(pairs.joined(separator: "&").utf8)
            }
        }
        let (status, data) = try await ProviderClient.send(request)
        guard status == 200 else { throw ProviderFailure.unauthorized }
        if data.isEmpty { return [:] }
        guard let reply = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw ProviderFailure.malformed }
        return reply
    }

    public func connect(_ profile: ModelProfile, open: @MainActor @Sendable (URL) -> Bool) async throws -> ModelProfile {
        guard [.chatGPT, .router].contains(profile.kind) else { throw ProviderFailure.destination }
        _ = try profile.url(models: true)
        let chat = profile.kind == .chatGPT
        if let id = profile.registration {
            guard active.insert(id).inserted else { throw ProviderFailure.unavailable }
        }
        defer { if let id = profile.registration { active.remove(id) } }
        let old = chat ? try await tokens(profile) : nil
        let listener = try Loopback()
        defer { close(listener.fd) }
        let callback = "http://\(chat ? "127.0.0.1" : "localhost"):\(listener.port)/auth/callback"
        let state = UUID().uuidString
        let nonce = UUID().uuidString
        let verifier = UUID().uuidString + UUID().uuidString
        var params = ["state": state, "code_challenge_method": "S256",
                      "code_challenge": Data(SHA256.hash(data: Data(verifier.utf8))).url64]
        if chat {
            let host = UserDefaults.standard.string(forKey: "oauthHost") ?? "urn:uuid:" + UUID().uuidString.lowercased()
            UserDefaults.standard.set(host, forKey: "oauthHost")
            params["ext_agent_host_id"] = host
            params["client_id"] = profile.registration ?? "dynamic_agent_client"
            if profile.registration == nil { params["agent_name_hint"] = "specs" }
            params["id_token_hint"] = old?.identity
            params["response_type"] = "code"
            params["redirect_uri"] = callback
            params["resource"] = resource
            params["nonce"] = nonce
            params["scope"] = "openid profile email offline_access resource.invoke chatgpt.tokens.use.direct"
        } else { params["callback_url"] = callback }
        var components = URLComponents(string: chat ? issuer + "/api/accounts/authorize" : "https://openrouter.ai/auth")!
        components.queryItems = params.map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let url = components.url, await open(url) else { throw ProviderFailure.unavailable }
        let worker = Task.detached { try listener.receive(state: state) }
        let result = try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
        guard let code = result["code"], result["error"] == nil else { throw ProviderFailure.unauthorized }
        if !chat {
            let reply = try await call("https://openrouter.ai/api/v1/auth/keys",
                                       fields: ["code": code, "code_verifier": verifier, "code_challenge_method": "S256"], json: true)
            guard let key = reply["key"] as? String else { throw ProviderFailure.unauthorized }
            try await ProviderKeys.shared.update(profile, key: key)
            return profile
        }
        guard let id = result["client_id"] ?? profile.registration, !id.isEmpty, id != "dynamic_agent_client",
              profile.registration == nil || profile.registration == id else { throw ProviderFailure.unauthorized }
        var registered = profile
        registered.registration = id
        _ = try await exchange(registered, old: old, nonce: nonce, fields: [
            "grant_type": "authorization_code", "code": code, "code_verifier": verifier, "redirect_uri": callback
        ])
        return registered
    }

    private func exchange(_ profile: ModelProfile, old: Tokens?, nonce: String?, fields: [String: String]) async throws -> String {
        guard let id = profile.registration else { throw ProviderFailure.unauthorized }
        var grant = fields
        grant["resource"] = resource
        grant["client_id"] = id
        let reply = try await call(issuer + "/api/accounts/oauth/token", fields: grant)
        let scope = reply["scope"] as? String ?? (nonce == nil ? old?.scope : nil) ?? ""
        guard scope.split(separator: " ").contains("chatgpt.tokens.use.direct") else { throw ProviderFailure.plan }
        guard let access = reply["access_token"] as? String, let expiry = reply["expires_in"] as? Double,
              let refresh = reply["refresh_token"] as? String ?? (nonce == nil ? old?.refresh : nil),
              let identity = reply["id_token"] as? String ?? (nonce == nil ? old?.identity : nil)
        else { throw ProviderFailure.unauthorized }
        let subject: String
        if nonce == nil, reply["id_token"] == nil, let old { subject = old.subject }
        else { subject = try await verify(identity, client: id, nonce: nonce) }
        let fingerprint = Data(SHA256.hash(data: Data(subject.utf8))).url64
        let saved = UserDefaults.standard.string(forKey: "subject." + id)
        guard (old?.subject ?? subject) == subject, (saved ?? fingerprint) == fingerprint else { throw ProviderFailure.unauthorized }
        let value = Tokens(subject: subject, identity: identity, access: access, refresh: refresh,
                           expires: Date().addingTimeInterval(expiry), scope: scope)
        try Task.checkCancellation()
        try await ProviderKeys.shared.update(profile, key: JSONEncoder().encode(value).base64EncodedString())
        UserDefaults.standard.set(fingerprint, forKey: "subject." + id)
        return access
    }

    func access(_ profile: ModelProfile) async throws -> String {
        guard let id = profile.registration else { throw ProviderFailure.unauthorized }
        while active.contains(id) { try await Task.sleep(for: .milliseconds(100)) }
        active.insert(id)
        defer { active.remove(id) }
        guard let old = try await tokens(profile) else { throw ProviderFailure.unauthorized }
        if old.expires.timeIntervalSinceNow > 90 { return old.access }
        return try await exchange(profile, old: old, nonce: nil, fields: ["grant_type": "refresh_token", "refresh_token": old.refresh])
    }

    public func disconnect(_ profile: ModelProfile) async throws {
        if profile.kind == .chatGPT, let id = profile.registration {
            guard active.insert(id).inserted else { throw ProviderFailure.unavailable }
            defer { active.remove(id) }
            if let old = try await tokens(profile) {
                let config = try await call(issuer + "/.well-known/openid-configuration")
                guard let endpoint = config["revocation_endpoint"] as? String else { throw ProviderFailure.unavailable }
                _ = try await call(endpoint, fields: ["client_id": id, "token_type_hint": "refresh_token", "token": old.refresh])
            }
        }
        try await ProviderKeys.shared.update(profile, key: nil)
    }

    private func verify(_ jwt: String, client: String, nonce: String?) async throws -> String {
        let pieces = jwt.components(separatedBy: ".")
        guard pieces.count == 3,
              let header = try JSONSerialization.jsonObject(with: Data(url64: pieces[0])) as? [String: Any],
              header["alg"] as? String == "RS256", let kid = header["kid"] as? String
        else { throw ProviderFailure.unauthorized }
        let config = try await call(issuer + "/.well-known/openid-configuration")
        guard let endpoint = config["jwks_uri"] as? String else { throw ProviderFailure.unauthorized }
        let jwks = try await call(endpoint)
        guard let keys = jwks["keys"] as? [[String: Any]],
              let key = keys.first(where: { $0["kid"] as? String == kid && $0["kty"] as? String == "RSA" }),
              let n = key["n"] as? String, let e = key["e"] as? String else { throw ProviderFailure.unauthorized }
        func der(_ tag: UInt8, _ data: Data) throws -> Data {
            guard !data.isEmpty, data.count < 8192 else { throw ProviderFailure.unauthorized }
            let bytes = tag == 2 && data[0] >= 128 ? Data([0]) + data : data
            let length = bytes.count
            if length < 128 { return Data([tag, UInt8(length)]) + bytes }
            if length < 256 { return Data([tag, 129, UInt8(length)]) + bytes }
            return Data([tag, 130, UInt8(length >> 8), UInt8(length & 255)]) + bytes
        }
        let encoded = try der(48, der(2, Data(url64: n)) + der(2, Data(url64: e)))
        let attrs = [kSecAttrKeyType as String: kSecAttrKeyTypeRSA, kSecAttrKeyClass as String: kSecAttrKeyClassPublic]
        let signed = Data(pieces.prefix(2).joined(separator: ".").utf8)
        let signature = try Data(url64: pieces[2])
        guard let publicKey = SecKeyCreateWithData(encoded as CFData, attrs as CFDictionary, nil),
              SecKeyVerifySignature(publicKey, .rsaSignatureMessagePKCS1v15SHA256, signed as CFData, signature as CFData, nil),
              let claims = try JSONSerialization.jsonObject(with: Data(url64: pieces[1])) as? [String: Any],
              claims["iss"] as? String == issuer, let expiry = claims["exp"] as? Double, expiry > Date().timeIntervalSince1970,
              claims["aud"] as? String == client || claims["aud"] as? [String] == [client],
              nonce == nil || claims["nonce"] as? String == nonce,
              let subject = claims["sub"] as? String, !subject.isEmpty else { throw ProviderFailure.unauthorized }
        return subject
    }
}

import Foundation
import Security
import SpecsCore

public actor ProviderKeys {
    public static let shared = ProviderKeys()

    private func query(_ profile: ModelProfile) throws -> [String: Any] {
        let account = try profile.url(models: true).absoluteString
        return [kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: "app.specs.providers." + profile.kind.rawValue,
                kSecAttrAccount as String: account]
    }

    public func update(_ profile: ModelProfile, key: String?) throws {
        var attributes = try query(profile)
        guard let key else {
            let status = SecItemDelete(attributes as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else { throw ProviderFailure.credentials }
            return
        }
        guard !key.isEmpty, key.rangeOfCharacter(from: .whitespacesAndNewlines) == nil else {
            throw ProviderFailure.credentials
        }
        let data = [kSecValueData as String: Data(key.utf8)]
        let status = SecItemUpdate(attributes as CFDictionary, data as CFDictionary)
        if status == errSecItemNotFound {
            attributes[kSecValueData as String] = Data(key.utf8)
            attributes[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            guard SecItemAdd(attributes as CFDictionary, nil) == errSecSuccess else { throw ProviderFailure.credentials }
        } else if status != errSecSuccess { throw ProviderFailure.credentials }
    }

    func read(_ profile: ModelProfile) throws -> String? {
        var attributes = try query(profile)
        attributes[kSecReturnData as String] = true
        var item: CFTypeRef?
        let status = SecItemCopyMatching(attributes as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = item as? Data, let key = String(data: data, encoding: .utf8)
        else { throw ProviderFailure.credentials }
        return key
    }
}

private final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

public struct ProviderClient: ModelClient {
    typealias Transport = @Sendable (URLRequest) async throws -> (Int, Data)
    private let transport: Transport
    private let credential: @Sendable (ModelProfile) async throws -> String?

    public init() {
        transport = Self.send
        credential = { try await ProviderKeys.shared.read($0) }
    }

    init(transport: @escaping Transport) {
        self.transport = transport
        credential = { _ in nil }
    }

    private static func send(_ request: URLRequest) async throws -> (Int, Data) {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForResource = 120
        let session = URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse else { throw ProviderFailure.unavailable }
        if http.statusCode != 200 { return (http.statusCode, Data()) }
        var data = Data()
        for try await byte in bytes {
            guard data.count < 4_194_304 else { throw ProviderFailure.malformed }
            data.append(byte)
        }
        return (http.statusCode, data)
    }

    private func request(_ profile: ModelProfile, body: Data? = nil) async throws -> [String: Any] {
        var request = URLRequest(url: try profile.url(models: body == nil), timeoutInterval: 90)
        if let key = try await credential(profile) {
            request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        }
        if let body {
            request.httpMethod = "POST"
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        do {
            try Task.checkCancellation()
            let (status, data) = try await transport(request)
            try Task.checkCancellation()
            switch status {
            case 200: break
            case 401, 403: throw ProviderFailure.unauthorized
            case 408, 504: throw ProviderFailure.timeout
            case 429: throw ProviderFailure.rateLimit
            default: throw ProviderFailure.unavailable
            }
            guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            else { throw ProviderFailure.malformed }
            return object
        } catch let error as ProviderFailure { throw error }
        catch let error as URLError where error.code == .timedOut { throw ProviderFailure.timeout }
        catch {
            if Task.isCancelled || error is CancellationError || (error as? URLError)?.code == .cancelled {
                throw CancellationError()
            }
            throw ProviderFailure.unavailable
        }
    }

    public func models(_ profile: ModelProfile) async throws -> [String] {
        let result = try await request(profile)
        let local = profile.kind == .ollama
        guard let rows = result[local ? "models" : "data"] as? [[String: Any]] else { throw ProviderFailure.malformed }
        return rows.compactMap { $0[local ? "name" : "id"] as? String }
            .filter { !$0.isEmpty && $0.utf8.count <= 256 && $0.rangeOfCharacter(from: .controlCharacters) == nil }.sorted()
    }

    public func complete(_ profile: ModelProfile, instruction: String, input: String) async throws -> String {
        let messages = [["role": "system", "content": instruction], ["role": "user", "content": input]]
        var payload: [String: Any] = ["model": profile.model, "messages": messages, "stream": false]
        if profile.kind == .ollama {
            payload["format"] = "json"
            payload["options"] = ["num_predict": 4096]
        } else {
            payload["max_tokens"] = 4096
        }
        let result = try await request(profile, body: JSONSerialization.data(withJSONObject: payload))
        let message: [String: Any]?
        if profile.kind == .ollama {
            message = result["message"] as? [String: Any]
        } else {
            let choices = result["choices"] as? [[String: Any]]
            message = choices?.first?["message"] as? [String: Any]
        }
        guard let text = message?["content"] as? String else { throw ProviderFailure.malformed }
        return text
    }
}

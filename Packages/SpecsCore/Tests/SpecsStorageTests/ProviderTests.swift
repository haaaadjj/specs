import Foundation
import SpecsCore
@testable import SpecsStorage
import Testing

struct ProviderTests {
    private func fixture(enhanced: Bool = false) throws -> (ModelRequest, [UUID: Reading]) {
        let source = ManagedSource(id: UUID(), folderID: UUID(), originalName: "Private.txt", type: .txt,
                                   contentHash: "abc", byteCount: 40, importedAt: Date(), availability: .imported)
        let lines = ["Matter has mass.", "Excluded"].map {
            Segment(sourceID: source.id, revision: "abc", locator: "Section", text: $0)
        }
        let readings = [source.id: Reading(segments: lines, warning: nil)]
        var profile = ModelProfile(.router)
        profile.model = "example/model"
        var preset = Preset()
        preset.sections = [.concepts]
        let plan = GenerationPlan(preset: preset, sources: [SelectionSnapshot(source: source, segments: [lines[0]])],
                                  provider: profile, enhanced: enhanced)
        return (try ModelRequest(plan, readings: readings), readings)
    }

    private func client(_ reply: String) -> ProviderClient {
        ProviderClient { request in
            let response = ["choices": [["message": ["content": reply]]]]
            return (200, try JSONSerialization.data(withJSONObject: response))
        }
    }

    @Test func consentAndEvidence() async throws {
        let (request, readings) = try fixture()
        #expect(!request.input.contains("Excluded"))
        #expect(!request.input.contains("Private.txt"))
        let good = client(#"{"items":[{"text":"Matter has mass.","source":"0","supplemental":false}]}"#)
        let engine = ModelEngine(client: good, authorized: request)
        let result = try await engine.generate(request.plan, readings: readings) { _ in }
        #expect(result.blocks.last?.citation?.segmentID == request.segments.first?.id)
        await #expect(throws: ProviderFailure.consent) {
            _ = try await engine.generate(request.plan, readings: readings) { _ in }
        }
        let extra = #"{"items":[{"text":"An addition","supplemental":true}]}"#
        for reply in [extra, #"{"items":[{"text":"Matter has mass.","source":"1","supplemental":false}]}"#,
                      #"{"items":[{"text":"Unsupported","source":"0","supplemental":false}]}"#] {
            let invalid = ModelEngine(client: client(reply), authorized: request)
            await #expect(throws: ProviderFailure.unsupported) {
                _ = try await invalid.generate(request.plan, readings: readings) { _ in }
            }
        }
        let invalid = ModelEngine(client: client("{}"), authorized: request)
        await #expect(throws: ProviderFailure.malformed) {
            _ = try await invalid.generate(request.plan, readings: readings) { _ in }
        }
        let (enhanced, context) = try fixture(enhanced: true)
        let enriched = ModelEngine(client: client(extra), authorized: enhanced)
        let output = try await enriched.generate(enhanced.plan, readings: context) { _ in }
        #expect(output.blocks.last?.supplemental == true)
        #expect(output.blocks.last?.citation == nil)
    }

    @Test func endpointAndTransportBoundaries() async throws {
        var local = ModelProfile(.ollama)
        local.endpoint = "https://example.com/api"
        #expect(throws: ProviderFailure.destination) { _ = try local.url(models: true) }
        var remote = ModelProfile(.compatible)
        remote.endpoint = "http://example.com"
        #expect(throws: ProviderFailure.destination) { _ = try remote.url(models: true) }
        for kind in ModelProfile.Kind.allCases where kind != .chatGPT {
            var profile = ModelProfile(kind)
            profile.model = "model"
            let fake = ProviderClient { request in
                let isOllama = kind == .ollama
                if request.httpMethod == "GET" {
                    #expect(request.url?.path.hasSuffix(isOllama ? "/tags" : "/models") == true)
                    return (200, Data((isOllama ? #"{"models":[{"name":"model"}]}"# : #"{"data":[{"id":"model"}]}"#).utf8))
                }
                #expect(request.url?.path.hasSuffix(isOllama ? "/api/chat" : "/chat/completions") == true)
                return (200, Data((isOllama ? #"{"message":{"content":"ok"}}"# : #"{"choices":[{"message":{"content":"ok"}}]}"#).utf8))
            }
            #expect(try await fake.models(profile) == ["model"])
            #expect(try await fake.complete(profile, instruction: "test", input: "[]") == "ok")
        }
        let profile = ModelProfile(.router)
        let limited = ProviderClient { _ in (429, Data()) }
        await #expect(throws: ProviderFailure.rateLimit) { _ = try await limited.models(profile) }
        let slow = ProviderClient { _ in throw URLError(.timedOut) }
        await #expect(throws: ProviderFailure.timeout) { _ = try await slow.models(profile) }
        let stopped = ProviderClient { _ in throw URLError(.cancelled) }
        await #expect(throws: CancellationError.self) { _ = try await stopped.models(profile) }
    }
}

extension ProviderTests {
    @Test func accountCatalogAndCompletedResponsesOnly() async throws {
        let client = ProviderClient { request in
            if request.httpMethod == "GET" {
                #expect(request.url?.absoluteString == "https://api.openai.com/v1/models")
                return (200, Data(#"{"models":[{"slug":"hidden"},{"visibility":"list","slug":"test","display_name":"Example"}]}"#.utf8))
            }
            #expect(request.url?.absoluteString == "https://api.openai.com/v1/responses")
            let body = try JSONSerialization.jsonObject(with: request.httpBody ?? Data()) as? [String: Any]
            #expect(body?["store"] as? Bool == false)
            #expect(body?["stream"] as? Bool == true)
            return (200, Data("""
            data: {"type":"response.output_text.delta","delta":"ok"}

            data: {"type":"response.completed"}

            """.utf8))
        }
        var profile = ModelProfile(.chatGPT)
        profile.model = "test"
        let choices = try await client.catalog(profile)
        #expect(choices.map(\.id) == ["test"])
        #expect(choices.first?.name == "Example")
        #expect(try await client.complete(profile, instruction: "test", input: "[]") == "ok")
        #expect(throws: ProviderFailure.malformed) {
            _ = try ProviderClient.responseText(Data(#"data: {"type":"response.output_text.delta","delta":"partial"}"#.utf8))
        }
        profile.endpoint = "https://example.org"
        #expect(throws: ProviderFailure.destination) { _ = try profile.url(models: false) }
    }
}

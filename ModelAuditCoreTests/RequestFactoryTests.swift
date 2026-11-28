import XCTest
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import ModelAuditCore

final class RequestFactoryTests: XCTestCase {
    func testOpenAIEndpointVariants() throws {
        let variants = [
            ("https://relay.test", "https://relay.test/v1/chat/completions"),
            ("https://relay.test/v1", "https://relay.test/v1/chat/completions"),
            ("https://relay.test/v1/", "https://relay.test/v1/chat/completions"),
            ("https://relay.test/api/v1", "https://relay.test/api/v1/chat/completions"),
            ("https://relay.test/v1/chat/completions", "https://relay.test/v1/chat/completions")
        ]
        for (base, expected) in variants {
            let configuration = AuditConfiguration(baseURL: base, apiKey: "secret")
            let endpoint = try RequestFactory.endpoint(for: configuration)
            XCTAssertEqual(endpoint.absoluteString, expected)
        }
    }

    func testOpenAIRequestContainsBearerStreamingAndModel() throws {
        let configuration = AuditConfiguration(baseURL: "http://127.0.0.1:8080/v1", apiKey: "secret")
        let definition = definition(.mathematics, family: .gpt)
        let probe = ProbeCatalog.prepare(definition, configuration: configuration)
        let request = try RequestFactory.makeRequest(configuration: configuration, probe: probe)

        XCTAssertEqual(request.url?.absoluteString, "http://127.0.0.1:8080/v1/chat/completions")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer secret")
        XCTAssertNil(request.value(forHTTPHeaderField: "anthropic-version"))
        let body = try jsonBody(request)
        XCTAssertEqual(body["model"] as? String, configuration.targetModel)
        XCTAssertEqual(body["stream"] as? Bool, true)
        XCTAssertEqual((body["stream_options"] as? [String: Any])?["include_usage"] as? Bool, true)
    }

    func testAnthropicRequestContainsVersionAndCitationDocument() throws {
        let configuration = AuditConfiguration(
            baseURL: "https://claude.test/v1",
            apiKey: "anthropic-secret",
            targetModel: "claude-3-5-sonnet-20241022",
            modelFamily: .claude,
            protocolKind: .anthropicNative
        )
        let definition = definition(.claudeCitations, family: .claude)
        let probe = ProbeCatalog.prepare(definition, configuration: configuration)
        let request = try RequestFactory.makeRequest(configuration: configuration, probe: probe)

        XCTAssertEqual(request.url?.absoluteString, "https://claude.test/v1/messages")
        XCTAssertEqual(request.value(forHTTPHeaderField: "x-api-key"), "anthropic-secret")
        XCTAssertEqual(request.value(forHTTPHeaderField: "anthropic-version"), "2023-06-01")
        XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))

        let body = try jsonBody(request)
        let messages = try XCTUnwrap(body["messages"] as? [[String: Any]])
        let firstMessage = try XCTUnwrap(messages.first)
        let content = try XCTUnwrap(firstMessage["content"] as? [[String: Any]])
        let document = try XCTUnwrap(content.first)
        XCTAssertEqual(document["type"] as? String, "document")
        XCTAssertEqual((document["citations"] as? [String: Any])?["enabled"] as? Bool, true)
        XCTAssertTrue(((document["source"] as? [String: Any])?["data"] as? String)?.contains(probe.expectedAnswer ?? "") == true)
    }

    func testGPTToolProbeForcesExpectedFunction() throws {
        let configuration = AuditConfiguration(apiKey: "secret")
        let probe = ProbeCatalog.prepare(definition(.gptToolCalling, family: .gpt), configuration: configuration)
        let request = try RequestFactory.makeRequest(configuration: configuration, probe: probe)
        let body = try jsonBody(request)
        let tools = try XCTUnwrap(body["tools"] as? [[String: Any]])
        let firstTool = try XCTUnwrap(tools.first)
        let function = try XCTUnwrap(firstTool["function"] as? [String: Any])
        XCTAssertEqual(function["name"] as? String, "record_temperature")
        XCTAssertNotNil(body["tool_choice"])
    }

    func testNewFamiliesUseOpenAICompatibleRequests() throws {
        let targets: [(ModelFamily, String)] = [
            (.qwen, "qwen-plus"),
            (.kimi, "kimi-k2"),
            (.gemini, "gemini-2.5-pro"),
            (.llama, "llama-3.1-8b-instruct")
        ]
        for (family, model) in targets {
            let configuration = AuditConfiguration(apiKey: "secret", targetModel: model, modelFamily: family)
            let probe = ProbeCatalog.prepare(definition(.mathematics, family: family), configuration: configuration)
            let request = try RequestFactory.makeRequest(configuration: configuration, probe: probe)
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer secret")
            XCTAssertEqual(try jsonBody(request)["model"] as? String, model)
        }
    }

    func testReservedProtocolsThrow() {
        for kind in [
            APIProtocolKind.glmNative, .deepSeekNative, .qwenNative, .kimiNative, .geminiNative, .llamaNative
        ] {
            let configuration = AuditConfiguration(apiKey: "secret", protocolKind: kind)
            let probe = ProbeCatalog.prepare(definition(.mathematics, family: .gpt), configuration: configuration)
            XCTAssertThrowsError(try RequestFactory.makeRequest(configuration: configuration, probe: probe))
        }
    }

    private func definition(_ kind: ProbeKind, family: ModelFamily) -> ProbeDefinition {
        ProbeCatalog.definitions(for: family).first { $0.kind == kind }!
    }

    private func jsonBody(_ request: URLRequest) throws -> [String: Any] {
        let data = try XCTUnwrap(request.httpBody)
        return try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }
}

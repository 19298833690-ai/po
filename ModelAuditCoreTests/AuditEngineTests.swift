import XCTest
@testable import ModelAuditCore

final class AuditEngineTests: XCTestCase {
    func testEngineRunsAllGPTProbesAndCollectsMetrics() async throws {
        let engine = AuditEngine(client: SuccessfulStubClient())
        let configuration = AuditConfiguration(apiKey: "secret", rounds: 1)
        let counter = EventCounter()
        let results = try await engine.run(configuration: configuration) { event in
            if case .completed = event {
                await counter.increment()
            }
        }

        XCTAssertEqual(results.count, 6)
        let completed = await counter.value
        XCTAssertEqual(completed, 6)
        XCTAssertTrue(results.allSatisfy { $0.evaluation.status == .passed })
        XCTAssertTrue(results.allSatisfy { $0.response?.inputTokens == 12 })
        XCTAssertTrue(results.allSatisfy { $0.response?.outputTokens == 4 })
        XCTAssertTrue(results.allSatisfy { $0.response?.timeToFirstToken == 0.1 })
    }

    func testEngineRunsAllNewModelFamilies() async throws {
        let engine = AuditEngine(client: SuccessfulStubClient())
        let cases: [(ModelFamily, String, Int)] = [
            (.qwen, "qwen-plus", 6),
            (.kimi, "kimi-k2", 7),
            (.gemini, "gemini-2.5-pro", 6),
            (.llama, "llama-3.1-8b-instruct", 6)
        ]
        for (family, target, expectedCount) in cases {
            let configuration = AuditConfiguration(
                apiKey: "secret",
                targetModel: target,
                modelFamily: family,
                rounds: 1
            )
            let results = try await engine.run(configuration: configuration) { _ in }
            XCTAssertEqual(results.count, expectedCount, family.displayName)
            XCTAssertFalse(results.contains { $0.evaluation.status == .failed }, family.displayName)
            XCTAssertFalse(results.contains { $0.evaluation.status == .error }, family.displayName)
        }
    }

    func testEngineRecordsErrorsAndContinues() async throws {
        let engine = AuditEngine(client: FailingStubClient())
        let configuration = AuditConfiguration(apiKey: "secret", rounds: 1)
        let results = try await engine.run(configuration: configuration) { _ in }
        XCTAssertEqual(results.count, 6)
        XCTAssertTrue(results.allSatisfy { $0.evaluation.status == .error })
        XCTAssertTrue(results.allSatisfy { $0.errorMessage?.contains("HTTP 503") == true })
    }
}

private actor EventCounter {
    var value = 0

    func increment() {
        value += 1
    }
}

private struct SuccessfulStubClient: ProviderClient {
    func execute(
        probe: PreparedProbe,
        configuration: AuditConfiguration
    ) async throws -> ProviderResponse {
        let content: String
        var citations = 0
        var toolCalls: [ToolCall] = []
        switch probe.definition.kind {
        case .knowledgeCutoff:
            content = #"{"declaredModel":"stub","knowledgeCutoff":"2023-07"}"#
        case .gptToolCalling:
            content = ""
            toolCalls = [ToolCall(name: "record_temperature", arguments: #"{"city":"Paris","unit":"celsius"}"#)]
        case .claudeCitations:
            content = "\(probe.expectedAnswer ?? "") [1]"
            citations = 1
        case .kimiCitations:
            content = "Project Northstar uses \(probe.expectedAnswer ?? "") [1] [2]"
        case .geminiVersionTimeline:
            content = #"{"declaredModel":"Gemini stub","releaseDate":"2025-03","knowledgeCutoff":"unknown"}"#
        case .llamaVersionFeatures:
            let parts = (probe.expectedAnswer ?? "").split(separator: "|").map(String.init)
            let data = try JSONSerialization.data(withJSONObject: [
                "declaredModel": "Llama \(parts[0])",
                "parameterSize": parts[1],
                "contextTokens": Int(parts[2]) ?? 0,
                "openWeights": true
            ])
            content = String(decoding: data, as: UTF8.self)
        default:
            content = probe.expectedAnswer ?? ""
        }
        return ProviderResponse(
            content: content,
            model: configuration.targetModel,
            inputTokens: 12,
            outputTokens: 4,
            timeToFirstToken: 0.1,
            totalDuration: 0.4,
            rawResponse: "stub-raw",
            citationCount: citations,
            toolCalls: toolCalls
        )
    }
}

private struct FailingStubClient: ProviderClient {
    func execute(
        probe: PreparedProbe,
        configuration: AuditConfiguration
    ) async throws -> ProviderResponse {
        throw ProviderError.httpStatus(503, "unavailable")
    }
}

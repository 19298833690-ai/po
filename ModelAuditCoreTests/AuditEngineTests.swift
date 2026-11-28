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

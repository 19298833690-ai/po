import XCTest
@testable import ModelAuditCore

final class ReportTests: XCTestCase {
    func testAnalyzerFindsIntermittentFailuresMismatchAndNeedleFailure() {
        let configuration = AuditConfiguration(apiKey: "secret", rounds: 2)
        let math = ProbeCatalog.prepare(definition(.mathematics), configuration: configuration)
        let matching = ProviderResponse(content: "1265", model: configuration.targetModel)
        let wrong = ProviderResponse(content: "0", model: configuration.targetModel)
        let pass = ProbeResult(
            round: 1,
            probe: math,
            response: matching,
            evaluation: Evaluation(status: .passed)
        )
        let failure = ProbeResult(
            round: 2,
            probe: math,
            response: wrong,
            evaluation: Evaluation(status: .failed)
        )
        let mismatch = ProbeResult(
            round: 2,
            probe: math,
            response: ProviderResponse(content: "1265", model: "another-model"),
            evaluation: Evaluation(status: .warning)
        )
        let needle = ProbeCatalog.prepare(definition(.claudeNeedle, family: .claude), configuration: configuration)
        let needleFailure = ProbeResult(
            round: 2,
            probe: needle,
            response: wrong,
            evaluation: Evaluation(status: .failed)
        )

        let items = ReportAnalyzer.suspicions(
            results: [pass, failure, mismatch, needleFailure],
            configuration: configuration
        )
        let titles = items.map(\.title)
        XCTAssertTrue(titles.contains { $0.contains("疑似间歇路由掺水") })
        XCTAssertTrue(titles.contains("返回 model 与目标不一致"))
        XCTAssertTrue(titles.contains("长上下文埋针召回失败"))
        XCTAssertTrue(titles.contains("数学推理校验未通过"))
    }

    func testAnalyzerFindsCutoffInstability() {
        let configuration = AuditConfiguration(apiKey: "secret", rounds: 2)
        let probe = ProbeCatalog.prepare(definition(.knowledgeCutoff), configuration: configuration)
        let results = ["2023-07", "2024-01"].enumerated().map { index, cutoff in
            ProbeResult(
                round: index + 1,
                probe: probe,
                response: ProviderResponse(content: "", model: configuration.targetModel),
                evaluation: Evaluation(status: .warning, observedValue: cutoff)
            )
        }
        let items = ReportAnalyzer.suspicions(results: results, configuration: configuration)
        XCTAssertTrue(items.contains { $0.title == "多轮知识截止自述不一致" })
    }

    func testAnalyzerFindsKimiLongDocumentAndGeminiTimelineInstability() {
        let configuration = AuditConfiguration(
            apiKey: "secret",
            targetModel: "gemini-2.5-pro",
            modelFamily: .gemini,
            rounds: 2
        )
        let kimi = ProbeCatalog.prepare(definition(.kimiLongDocument, family: .kimi), configuration: configuration)
        let longFailure = ProbeResult(
            round: 1,
            probe: kimi,
            response: ProviderResponse(content: "wrong", model: configuration.targetModel),
            evaluation: Evaluation(status: .failed)
        )
        let timeline = ProbeCatalog.prepare(definition(.geminiVersionTimeline, family: .gemini), configuration: configuration)
        let timelineResults = ["Gemini 2.5 Pro|2025-03|unknown", "Gemini 2.0 Flash|2025-02|unknown"].enumerated().map { index, value in
            ProbeResult(
                round: index + 1,
                probe: timeline,
                response: ProviderResponse(content: "", model: configuration.targetModel),
                evaluation: Evaluation(status: .warning, observedValue: value)
            )
        }
        let items = ReportAnalyzer.suspicions(
            results: [longFailure] + timelineResults,
            configuration: configuration
        )
        XCTAssertTrue(items.contains { $0.title == "长上下文埋针召回失败" })
        XCTAssertTrue(items.contains { $0.title == "多轮 Gemini 版本时间线自述不一致" })
        XCTAssertFalse(items.contains { $0.title == "模型专属能力探针未通过" && $0.detail.contains("Kimi 长文档") })
    }

    func testReportContainsRawDataMetricsButNeverAPIKey() {
        let configuration = AuditConfiguration(apiKey: "super-secret-key", rounds: 1)
        let probe = ProbeCatalog.prepare(definition(.mathematics), configuration: configuration)
        let response = ProviderResponse(
            content: "1265",
            model: configuration.targetModel,
            inputTokens: 42,
            outputTokens: 1,
            timeToFirstToken: 0.123,
            totalDuration: 0.456,
            rawResponse: #"{"id":"raw-response-id"}"#
        )
        let result = ProbeResult(
            round: 1,
            probe: probe,
            response: response,
            evaluation: Evaluation(status: .passed, notes: ["完全匹配"])
        )
        let report = ReportGenerator.text(configuration: configuration, results: [result], suspicions: [])

        XCTAssertTrue(report.contains("super-secret-key") == false)
        XCTAssertTrue(report.contains("API Key：未写入报告"))
        XCTAssertTrue(report.contains("原始返回内容：\n1265"))
        XCTAssertTrue(report.contains("raw-response-id"))
        XCTAssertTrue(report.contains("输入 tokens：42"))
        XCTAssertTrue(report.contains("0.123 s"))
        XCTAssertTrue(report.contains("未发现内置规则疑点"))
    }

    func testSummaryCountsAndAverages() {
        let configuration = AuditConfiguration(apiKey: "secret")
        let probe = ProbeCatalog.prepare(definition(.mathematics), configuration: configuration)
        let first = ProbeResult(
            round: 1,
            probe: probe,
            response: ProviderResponse(content: "1265", timeToFirstToken: 0.2, totalDuration: 0.4),
            evaluation: Evaluation(status: .passed)
        )
        let second = ProbeResult(
            round: 2,
            probe: probe,
            response: ProviderResponse(content: "0", timeToFirstToken: 0.4, totalDuration: 0.8),
            evaluation: Evaluation(status: .failed)
        )
        let summary = RunSummary(results: [first, second])
        XCTAssertEqual(summary.total, 2)
        XCTAssertEqual(summary.passed, 1)
        XCTAssertEqual(summary.failed, 1)
        XCTAssertEqual(summary.averageTTFT ?? 0, 0.3, accuracy: 0.0001)
        XCTAssertEqual(summary.averageDuration ?? 0, 0.6, accuracy: 0.0001)
    }

    private func definition(_ kind: ProbeKind, family: ModelFamily = .gpt) -> ProbeDefinition {
        ProbeCatalog.definitions(for: family).first { $0.kind == kind }!
    }
}

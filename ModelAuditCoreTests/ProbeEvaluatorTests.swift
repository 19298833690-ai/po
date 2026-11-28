import XCTest
@testable import ModelAuditCore

final class ProbeEvaluatorTests: XCTestCase {
    func testCatalogIncludesGeneralAndFamilySpecificProbes() {
        XCTAssertEqual(ProbeCatalog.definitions(for: .gpt).count, 6)
        XCTAssertEqual(ProbeCatalog.definitions(for: .claude).count, 7)
        XCTAssertEqual(ProbeCatalog.definitions(for: .glm).count, 6)
        XCTAssertEqual(ProbeCatalog.definitions(for: .deepSeek).count, 6)
        XCTAssertEqual(ProbeCatalog.definitions(for: .qwen).count, 6)
        XCTAssertEqual(ProbeCatalog.definitions(for: .kimi).count, 7)
        XCTAssertEqual(ProbeCatalog.definitions(for: .gemini).count, 6)
        XCTAssertEqual(ProbeCatalog.definitions(for: .llama).count, 6)
        XCTAssertEqual(ModelFamily.allCases.count, 8)
        for family in ModelFamily.allCases {
            XCTAssertEqual(Array(ProbeCatalog.definitions(for: family).prefix(4)).map(\.kind), [
                .mathematics, .strictJSON, .instructionFollowing, .randomFingerprint
            ])
        }
    }

    func testRandomFingerprintChangesEachRound() {
        let configuration = AuditConfiguration(apiKey: "secret")
        let definition = ProbeCatalog.definitions(for: .gpt).first { $0.kind == .randomFingerprint }!
        let first = ProbeCatalog.prepare(definition, configuration: configuration)
        let second = ProbeCatalog.prepare(definition, configuration: configuration)
        XCTAssertNotEqual(first.expectedAnswer, second.expectedAnswer)
        XCTAssertTrue(first.prompt.contains(first.expectedAnswer!))
    }

    func testStrictJSONPassesAndMarkdownFails() {
        let configuration = AuditConfiguration(apiKey: "secret")
        let probe = ProbeCatalog.prepare(definition(.strictJSON), configuration: configuration)
        let valid = #"{"tags":["alpha","beta"],"count":3,"status":"ok"}"#
        XCTAssertEqual(evaluate(probe, content: valid, configuration: configuration).status, .passed)
        XCTAssertEqual(evaluate(probe, content: "```json\n\(valid)\n```", configuration: configuration).status, .failed)
        XCTAssertEqual(evaluate(probe, content: #"{"status":"ok","count":3,"tags":["alpha","beta"],"extra":0}"#, configuration: configuration).status, .failed)
    }

    func testDeterministicReasoningAndInstructionChecks() {
        let configuration = AuditConfiguration(apiKey: "secret")
        let math = ProbeCatalog.prepare(definition(.mathematics), configuration: configuration)
        XCTAssertEqual(evaluate(math, content: "1265", configuration: configuration).status, .passed)
        XCTAssertEqual(evaluate(math, content: "The answer is 1265", configuration: configuration).status, .failed)

        let instruction = ProbeCatalog.prepare(definition(.instructionFollowing), configuration: configuration)
        XCTAssertEqual(evaluate(instruction, content: "ALPHA\nbeta\n42", configuration: configuration).status, .passed)
        XCTAssertEqual(evaluate(instruction, content: "alpha\nbeta\n42", configuration: configuration).status, .failed)
    }

    func testReturnedModelMismatchDowngradesPassToWarning() {
        let configuration = AuditConfiguration(apiKey: "secret", targetModel: "gpt-4o-mini")
        let probe = ProbeCatalog.prepare(definition(.mathematics), configuration: configuration)
        let response = ProviderResponse(content: "1265", model: "different-model")
        XCTAssertEqual(ProbeCatalog.evaluate(probe, response: response, configuration: configuration).status, .warning)
    }

    func testKnowledgeCutoffKnownUnknownAndOverride() {
        let gpt = AuditConfiguration(apiKey: "secret", targetModel: "gpt-4o-mini")
        let cutoff = ProbeCatalog.prepare(definition(.knowledgeCutoff), configuration: gpt)
        XCTAssertEqual(cutoff.expectedCutoff, "2023-07")
        let correct = #"{"declaredModel":"gpt-4o-mini","knowledgeCutoff":"2023-07-31"}"#
        XCTAssertEqual(evaluate(cutoff, content: correct, configuration: gpt).status, .passed)
        let wrong = #"{"declaredModel":"gpt-4o-mini","knowledgeCutoff":"2024-01"}"#
        XCTAssertEqual(evaluate(cutoff, content: wrong, configuration: gpt).status, .failed)

        let glm = AuditConfiguration(apiKey: "secret", targetModel: "future-glm", modelFamily: .glm)
        let unknown = ProbeCatalog.prepare(definition(.knowledgeCutoff, family: .glm), configuration: glm)
        let unknownResult = evaluate(unknown, content: #"{"declaredModel":"future-glm","knowledgeCutoff":"unknown"}"#, configuration: glm)
        XCTAssertEqual(unknownResult.status, .warning)
        XCTAssertEqual(unknownResult.observedValue, "unknown")

        let overridden = AuditConfiguration(
            apiKey: "secret",
            targetModel: "future-glm",
            modelFamily: .glm,
            expectedKnowledgeCutoff: "2025-01"
        )
        let overrideProbe = ProbeCatalog.prepare(definition(.knowledgeCutoff, family: .glm), configuration: overridden)
        let overrideResult = evaluate(overrideProbe, content: #"{"declaredModel":"future-glm","knowledgeCutoff":"2025-01-15"}"#, configuration: overridden)
        XCTAssertEqual(overrideResult.status, .passed)
    }

    func testGPTToolCallingValidation() {
        let configuration = AuditConfiguration(apiKey: "secret")
        let probe = ProbeCatalog.prepare(definition(.gptToolCalling), configuration: configuration)
        let call = ToolCall(name: "record_temperature", arguments: #"{"city":"Paris","unit":"celsius"}"#)
        XCTAssertEqual(evaluate(probe, content: "", configuration: configuration, toolCalls: [call]).status, .passed)
        XCTAssertEqual(evaluate(probe, content: "Paris", configuration: configuration).status, .failed)
    }

    func testClaudeCitationsInNativeAndCompatibleModes() {
        let native = AuditConfiguration(
            apiKey: "secret",
            targetModel: "claude-3-5-sonnet-20241022",
            modelFamily: .claude,
            protocolKind: .anthropicNative
        )
        let probe = ProbeCatalog.prepare(definition(.claudeCitations, family: .claude), configuration: native)
        let code = probe.expectedAnswer!
        XCTAssertEqual(evaluate(probe, content: code, configuration: native, citationCount: 1).status, .passed)
        XCTAssertEqual(evaluate(probe, content: code, configuration: native, citationCount: 0).status, .failed)

        var compatible = native
        compatible.protocolKind = .openAICompatible
        let compatibleProbe = ProbeCatalog.prepare(probe.definition, configuration: compatible)
        let compatibleCode = compatibleProbe.expectedAnswer!
        XCTAssertEqual(evaluate(compatibleProbe, content: "\(compatibleCode) [1]", configuration: compatible).status, .passed)
        XCTAssertEqual(evaluate(compatibleProbe, content: compatibleCode, configuration: compatible).status, .failed)
    }

    func testLongNeedleAndFamilyCapabilities() {
        let claude = AuditConfiguration(
            apiKey: "secret",
            targetModel: "claude-3-5-sonnet-20241022",
            modelFamily: .claude,
            protocolKind: .anthropicNative
        )
        let needle = ProbeCatalog.prepare(definition(.claudeNeedle, family: .claude), configuration: claude)
        XCTAssertGreaterThanOrEqual(needle.haystackCharacterCount, 60_000)
        XCTAssertTrue(needle.prompt.contains(needle.expectedAnswer!))
        XCTAssertEqual(evaluate(needle, content: needle.expectedAnswer!, configuration: claude).status, .passed)
        XCTAssertEqual(evaluate(needle, content: "wrong", configuration: claude).status, .failed)

        let glm = AuditConfiguration(apiKey: "secret", targetModel: "glm-4-plus", modelFamily: .glm)
        let glmProbe = ProbeCatalog.prepare(definition(.glmChineseConstraints, family: .glm), configuration: glm)
        XCTAssertEqual(evaluate(glmProbe, content: glmProbe.expectedAnswer!, configuration: glm).status, .passed)

        let deepSeek = AuditConfiguration(apiKey: "secret", targetModel: "deepseek-chat", modelFamily: .deepSeek)
        let codeProbe = ProbeCatalog.prepare(definition(.deepSeekCodeReasoning, family: .deepSeek), configuration: deepSeek)
        XCTAssertEqual(evaluate(codeProbe, content: "21,54", configuration: deepSeek).status, .passed)
    }

    func testQwenKnowledgeCutoffAndMixedLanguageCapability() {
        let configuration = AuditConfiguration(apiKey: "secret", targetModel: "qwen-plus", modelFamily: .qwen)
        let cutoff = ProbeCatalog.prepare(definition(.knowledgeCutoff, family: .qwen), configuration: configuration)
        let cutoffResult = evaluate(
            cutoff,
            content: #"{"declaredModel":"qwen-plus","knowledgeCutoff":"unknown"}"#,
            configuration: configuration
        )
        XCTAssertEqual(cutoffResult.status, .warning)

        let capability = ProbeCatalog.prepare(definition(.qwenCapability, family: .qwen), configuration: configuration)
        XCTAssertEqual(evaluate(capability, content: capability.expectedAnswer!, configuration: configuration).status, .passed)
        let wrong = #"{"translation":"throughput","square":141,"ordered":["甲","乙","丙"]}"#
        XCTAssertEqual(evaluate(capability, content: wrong, configuration: configuration).status, .failed)
    }

    func testKimiLongDocumentAndDualSourceCitations() {
        let configuration = AuditConfiguration(apiKey: "secret", targetModel: "kimi-k2", modelFamily: .kimi)
        let longDocument = ProbeCatalog.prepare(definition(.kimiLongDocument, family: .kimi), configuration: configuration)
        XCTAssertGreaterThanOrEqual(longDocument.haystackCharacterCount, 120_000)
        let tokens = longDocument.expectedAnswer!.split(separator: "|").map(String.init)
        XCTAssertEqual(tokens.count, 2)
        XCTAssertTrue(longDocument.prompt.contains(tokens[0]))
        XCTAssertTrue(longDocument.prompt.contains(tokens[1]))
        XCTAssertEqual(evaluate(longDocument, content: longDocument.expectedAnswer!, configuration: configuration).status, .passed)
        XCTAssertEqual(evaluate(longDocument, content: tokens[0], configuration: configuration).status, .failed)

        let citations = ProbeCatalog.prepare(definition(.kimiCitations, family: .kimi), configuration: configuration)
        let code = citations.expectedAnswer!
        XCTAssertEqual(evaluate(citations, content: "Project Northstar uses \(code) [1] [2]", configuration: configuration).status, .passed)
        XCTAssertEqual(evaluate(citations, content: "Project Northstar uses \(code) [2]", configuration: configuration).status, .failed)
    }

    func testGeminiTimelineAndSpatialReasoning() {
        let configuration = AuditConfiguration(
            apiKey: "secret",
            targetModel: "gemini-2.5-pro",
            modelFamily: .gemini,
            expectedKnowledgeCutoff: "2025-01"
        )
        let timeline = ProbeCatalog.prepare(definition(.geminiVersionTimeline, family: .gemini), configuration: configuration)
        let valid = #"{"declaredModel":"Gemini 2.5 Pro","releaseDate":"2025-03","knowledgeCutoff":"2025-01"}"#
        let validResult = evaluate(timeline, content: valid, configuration: configuration)
        XCTAssertEqual(validResult.status, .warning)
        XCTAssertNotNil(validResult.observedValue)
        let wrongCutoff = #"{"declaredModel":"Gemini 2.5 Pro","releaseDate":"2025-03","knowledgeCutoff":"2024-01"}"#
        XCTAssertEqual(evaluate(timeline, content: wrongCutoff, configuration: configuration).status, .failed)
        let invalidDate = #"{"declaredModel":"Gemini 2.5 Pro","releaseDate":"unknown","knowledgeCutoff":"2025-01"}"#
        XCTAssertEqual(evaluate(timeline, content: invalidDate, configuration: configuration).status, .failed)

        let reasoning = ProbeCatalog.prepare(definition(.geminiReasoning, family: .gemini), configuration: configuration)
        XCTAssertEqual(evaluate(reasoning, content: reasoning.expectedAnswer!, configuration: configuration).status, .passed)
        XCTAssertEqual(evaluate(reasoning, content: #"{"flat":[7,4,1,8,5,2,9,6,3],"cornerSum":21}"#, configuration: configuration).status, .failed)
    }

    func testLlamaVersionFeaturesAndReasoningStyle() {
        let configuration = AuditConfiguration(
            apiKey: "secret",
            targetModel: "llama-3.1-8b-instruct",
            modelFamily: .llama
        )
        let features = ProbeCatalog.prepare(definition(.llamaVersionFeatures, family: .llama), configuration: configuration)
        XCTAssertEqual(features.expectedAnswer, "3.1|8B|131072")
        let valid = #"{"declaredModel":"Llama 3.1 8B Instruct","parameterSize":"8B","contextTokens":131072,"openWeights":true}"#
        XCTAssertEqual(evaluate(features, content: valid, configuration: configuration).status, .passed)
        let wrongContext = #"{"declaredModel":"Llama 3.1 8B Instruct","parameterSize":"8B","contextTokens":4096,"openWeights":true}"#
        XCTAssertEqual(evaluate(features, content: wrongContext, configuration: configuration).status, .failed)

        var unknownConfiguration = configuration
        unknownConfiguration.targetModel = "custom-llama"
        let unknown = ProbeCatalog.prepare(definition(.llamaVersionFeatures, family: .llama), configuration: unknownConfiguration)
        XCTAssertNil(unknown.expectedAnswer)
        XCTAssertEqual(evaluate(unknown, content: valid, configuration: unknownConfiguration).status, .warning)

        let reasoning = ProbeCatalog.prepare(definition(.llamaReasoningStyle, family: .llama), configuration: configuration)
        XCTAssertEqual(evaluate(reasoning, content: "9 + 6 = 15\n15 / 3 = 5", configuration: configuration).status, .passed)
        XCTAssertEqual(evaluate(reasoning, content: "First: 9 + 6 = 15\nThen: 15 / 3 = 5", configuration: configuration).status, .failed)
    }

    private func definition(_ kind: ProbeKind, family: ModelFamily = .gpt) -> ProbeDefinition {
        ProbeCatalog.definitions(for: family).first { $0.kind == kind }!
    }

    private func evaluate(
        _ probe: PreparedProbe,
        content: String,
        configuration: AuditConfiguration,
        citationCount: Int = 0,
        toolCalls: [ToolCall] = []
    ) -> Evaluation {
        let response = ProviderResponse(
            content: content,
            model: configuration.targetModel,
            citationCount: citationCount,
            toolCalls: toolCalls
        )
        return ProbeCatalog.evaluate(probe, response: response, configuration: configuration)
    }
}

import Foundation

enum ModelFamily: String, CaseIterable, Identifiable, Codable, Sendable {
    case gpt
    case claude
    case glm
    case deepSeek
    case qwen
    case kimi
    case gemini
    case llama

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .gpt: "GPT"
        case .claude: "Claude"
        case .glm: "GLM"
        case .deepSeek: "DeepSeek"
        case .qwen: "Qwen（通义千问）"
        case .kimi: "Kimi"
        case .gemini: "Gemini"
        case .llama: "Llama"
        }
    }

    var suggestedModel: String {
        switch self {
        case .gpt: "gpt-4o-mini"
        case .claude: "claude-3-5-sonnet-20241022"
        case .glm: "glm-4-plus"
        case .deepSeek: "deepseek-chat"
        case .qwen: "qwen-plus"
        case .kimi: "kimi-k2"
        case .gemini: "gemini-2.5-pro"
        case .llama: "llama-3.1-8b-instruct"
        }
    }
}

enum APIProtocolKind: String, CaseIterable, Identifiable, Codable, Sendable {
    case openAICompatible
    case anthropicNative
    case glmNative
    case deepSeekNative
    case qwenNative
    case kimiNative
    case geminiNative
    case llamaNative

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .openAICompatible: "OpenAI 兼容模式"
        case .anthropicNative: "Anthropic Claude 原生模式"
        case .glmNative: "GLM 原生接口（预留）"
        case .deepSeekNative: "DeepSeek 原生接口（预留）"
        case .qwenNative: "Qwen 原生接口（预留）"
        case .kimiNative: "Kimi 原生接口（预留）"
        case .geminiNative: "Gemini 原生接口（预留）"
        case .llamaNative: "Llama 原生接口（预留）"
        }
    }

    var isImplemented: Bool {
        self == .openAICompatible || self == .anthropicNative
    }

    var baseAddressHint: String {
        switch self {
        case .openAICompatible:
            "可填 https://host/v1，也可填完整的 /v1/chat/completions 地址"
        case .anthropicNative:
            "可填 https://host 或 https://host/v1，请求路径为 /v1/messages"
        case .glmNative, .deepSeekNative, .qwenNative, .kimiNative, .geminiNative, .llamaNative:
            "该原生协议当前仅保留扩展入口，请使用 OpenAI 兼容模式"
        }
    }
}

struct AuditConfiguration: Equatable, Sendable {
    var baseURL: String
    var apiKey: String
    var targetModel: String
    var modelFamily: ModelFamily
    var protocolKind: APIProtocolKind
    var rounds: Int
    var expectedKnowledgeCutoff: String

    init(
        baseURL: String = "https://api.openai.com/v1",
        apiKey: String = "",
        targetModel: String = "gpt-4o-mini",
        modelFamily: ModelFamily = .gpt,
        protocolKind: APIProtocolKind = .openAICompatible,
        rounds: Int = 3,
        expectedKnowledgeCutoff: String = ""
    ) {
        self.baseURL = baseURL
        self.apiKey = apiKey
        self.targetModel = targetModel
        self.modelFamily = modelFamily
        self.protocolKind = protocolKind
        self.rounds = rounds
        self.expectedKnowledgeCutoff = expectedKnowledgeCutoff
    }

    func validate() throws {
        let trimmedBase = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let components = URLComponents(string: trimmedBase),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              components.host != nil else {
            throw ConfigurationError.invalidBaseURL
        }
        guard !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ConfigurationError.missingAPIKey
        }
        guard !targetModel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ConfigurationError.missingModel
        }
        guard (1...10).contains(rounds) else {
            throw ConfigurationError.invalidRounds
        }
        guard protocolKind.isImplemented else {
            throw ConfigurationError.unsupportedProtocol
        }
    }
}

enum ConfigurationError: LocalizedError {
    case invalidBaseURL
    case missingAPIKey
    case missingModel
    case invalidRounds
    case unsupportedProtocol

    var errorDescription: String? {
        switch self {
        case .invalidBaseURL: "Base 地址必须是有效的 http:// 或 https:// 地址"
        case .missingAPIKey: "请填写 API Key"
        case .missingModel: "请填写目标模型名称"
        case .invalidRounds: "测试轮次必须在 1 到 10 之间"
        case .unsupportedProtocol: "该原生协议尚未实现，请选择 OpenAI 兼容或 Anthropic 原生模式"
        }
    }
}

enum ProbeKind: String, Codable, Sendable {
    case mathematics = "general.math"
    case strictJSON = "general.strict_json"
    case instructionFollowing = "general.instruction"
    case randomFingerprint = "general.fingerprint"
    case knowledgeCutoff = "specific.knowledge_cutoff"
    case gptToolCalling = "gpt.tool_calling"
    case claudeCitations = "claude.citations"
    case claudeNeedle = "claude.needle"
    case glmChineseConstraints = "glm.chinese_constraints"
    case deepSeekCodeReasoning = "deepseek.code_reasoning"
    case qwenCapability = "qwen.capability"
    case kimiLongDocument = "kimi.long_document"
    case kimiCitations = "kimi.citations"
    case geminiVersionTimeline = "gemini.version_timeline"
    case geminiReasoning = "gemini.reasoning"
    case llamaVersionFeatures = "llama.version_features"
    case llamaReasoningStyle = "llama.reasoning_style"
}

struct ProbeDefinition: Identifiable, Hashable, Codable, Sendable {
    let kind: ProbeKind
    let title: String
    let subtitle: String
    let category: String
    let family: ModelFamily?

    var id: String { kind.rawValue }
}

struct PreparedProbe: Sendable {
    let definition: ProbeDefinition
    let prompt: String
    let expectedAnswer: String?
    let expectedCutoff: String?
    let citationDocument: String?
    let usesToolCalling: Bool
    let haystackCharacterCount: Int

    init(
        definition: ProbeDefinition,
        prompt: String,
        expectedAnswer: String? = nil,
        expectedCutoff: String? = nil,
        citationDocument: String? = nil,
        usesToolCalling: Bool = false,
        haystackCharacterCount: Int = 0
    ) {
        self.definition = definition
        self.prompt = prompt
        self.expectedAnswer = expectedAnswer
        self.expectedCutoff = expectedCutoff
        self.citationDocument = citationDocument
        self.usesToolCalling = usesToolCalling
        self.haystackCharacterCount = haystackCharacterCount
    }
}

struct ToolCall: Equatable, Sendable {
    var name: String
    var arguments: String

    init(name: String = "", arguments: String = "") {
        self.name = name
        self.arguments = arguments
    }
}

struct ProviderResponse: Sendable {
    let content: String
    let model: String?
    let inputTokens: Int?
    let outputTokens: Int?
    let timeToFirstToken: TimeInterval?
    let totalDuration: TimeInterval
    let rawResponse: String
    let citationCount: Int
    let toolCalls: [ToolCall]

    init(
        content: String,
        model: String? = nil,
        inputTokens: Int? = nil,
        outputTokens: Int? = nil,
        timeToFirstToken: TimeInterval? = nil,
        totalDuration: TimeInterval = 0,
        rawResponse: String = "",
        citationCount: Int = 0,
        toolCalls: [ToolCall] = []
    ) {
        self.content = content
        self.model = model
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.timeToFirstToken = timeToFirstToken
        self.totalDuration = totalDuration
        self.rawResponse = rawResponse
        self.citationCount = citationCount
        self.toolCalls = toolCalls
    }
}

enum ProbeStatus: String, Codable, Sendable {
    case passed
    case failed
    case warning
    case error

    var displayName: String {
        switch self {
        case .passed: "通过"
        case .failed: "未通过"
        case .warning: "需复核"
        case .error: "请求错误"
        }
    }
}

struct Evaluation: Sendable {
    var status: ProbeStatus
    var notes: [String]
    var observedValue: String?

    init(status: ProbeStatus, notes: [String] = [], observedValue: String? = nil) {
        self.status = status
        self.notes = notes
        self.observedValue = observedValue
    }
}

struct ProbeResult: Identifiable, Sendable {
    let id: UUID
    let round: Int
    let probe: PreparedProbe
    let response: ProviderResponse?
    let evaluation: Evaluation
    let errorMessage: String?
    let timestamp: Date

    init(
        id: UUID = UUID(),
        round: Int,
        probe: PreparedProbe,
        response: ProviderResponse?,
        evaluation: Evaluation,
        errorMessage: String? = nil,
        timestamp: Date = Date()
    ) {
        self.id = id
        self.round = round
        self.probe = probe
        self.response = response
        self.evaluation = evaluation
        self.errorMessage = errorMessage
        self.timestamp = timestamp
    }
}

struct Suspicion: Identifiable, Sendable {
    let id: UUID
    let title: String
    let detail: String

    init(id: UUID = UUID(), title: String, detail: String) {
        self.id = id
        self.title = title
        self.detail = detail
    }
}

struct RunSummary: Sendable {
    let passed: Int
    let failed: Int
    let warnings: Int
    let errors: Int
    let averageTTFT: TimeInterval?
    let averageDuration: TimeInterval?

    var total: Int { passed + failed + warnings + errors }

    init(results: [ProbeResult]) {
        passed = results.filter { $0.evaluation.status == .passed }.count
        failed = results.filter { $0.evaluation.status == .failed }.count
        warnings = results.filter { $0.evaluation.status == .warning }.count
        errors = results.filter { $0.evaluation.status == .error }.count

        let ttftValues = results.compactMap { $0.response?.timeToFirstToken }
        averageTTFT = ttftValues.isEmpty ? nil : ttftValues.reduce(0, +) / Double(ttftValues.count)

        let durations = results.compactMap { $0.response?.totalDuration }
        averageDuration = durations.isEmpty ? nil : durations.reduce(0, +) / Double(durations.count)
    }
}

enum LogLevel: Sendable {
    case info
    case success
    case failure
}

struct LogEntry: Identifiable, Sendable {
    let id: UUID
    let timestamp: Date
    let message: String
    let level: LogLevel

    init(id: UUID = UUID(), timestamp: Date = Date(), message: String, level: LogLevel = .info) {
        self.id = id
        self.timestamp = timestamp
        self.message = message
        self.level = level
    }
}

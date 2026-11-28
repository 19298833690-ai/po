import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

enum ProviderError: LocalizedError {
    case unsupportedProtocol
    case invalidURL
    case invalidResponse
    case networkUnavailable
    case httpStatus(Int, String)
    case remote(String)

    var errorDescription: String? {
        switch self {
        case .unsupportedProtocol:
            "所选原生协议仅保留扩展位置，当前请使用 OpenAI 兼容或 Anthropic 原生模式"
        case .invalidURL:
            "无法从 Base 地址构造请求 URL"
        case .invalidResponse:
            "服务返回了无法解析的响应"
        case .networkUnavailable:
            "当前测试平台不提供实时网络实现"
        case let .httpStatus(status, body):
            body.isEmpty ? "HTTP \(status)" : "HTTP \(status)：\(body)"
        case let .remote(message):
            "服务错误：\(message)"
        }
    }
}

enum RequestFactory {
    static let anthropicVersion = "2023-06-01"

    static func makeRequest(
        configuration: AuditConfiguration,
        probe: PreparedProbe
    ) throws -> URLRequest {
        try configuration.validate()
        let url = try endpoint(for: configuration)
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 180
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")

        let body: [String: Any]
        switch configuration.protocolKind {
        case .openAICompatible:
            request.setValue(
                "Bearer \(configuration.apiKey.trimmingCharacters(in: .whitespacesAndNewlines))",
                forHTTPHeaderField: "Authorization"
            )
            var openAIBody: [String: Any] = [
                "model": configuration.targetModel.trimmingCharacters(in: .whitespacesAndNewlines),
                "messages": [["role": "user", "content": probe.prompt]],
                "stream": true,
                "stream_options": ["include_usage": true],
                "max_tokens": maxTokens(for: probe)
            ]
            if probe.usesToolCalling {
                openAIBody["tools"] = [[
                    "type": "function",
                    "function": [
                        "name": "record_temperature",
                        "description": "Record a city temperature in the requested unit",
                        "parameters": [
                            "type": "object",
                            "properties": [
                                "city": ["type": "string"],
                                "unit": ["type": "string", "enum": ["celsius", "fahrenheit"]]
                            ],
                            "required": ["city", "unit"],
                            "additionalProperties": false
                        ]
                    ]
                ]]
                openAIBody["tool_choice"] = [
                    "type": "function",
                    "function": ["name": "record_temperature"]
                ]
            }
            body = openAIBody

        case .anthropicNative:
            request.setValue(
                configuration.apiKey.trimmingCharacters(in: .whitespacesAndNewlines),
                forHTTPHeaderField: "x-api-key"
            )
            request.setValue(anthropicVersion, forHTTPHeaderField: "anthropic-version")
            let messageContent: Any
            if let document = probe.citationDocument {
                messageContent = [
                    [
                        "type": "document",
                        "source": [
                            "type": "text",
                            "media_type": "text/plain",
                            "data": document
                        ],
                        "title": "Calibration memo",
                        "citations": ["enabled": true]
                    ],
                    ["type": "text", "text": probe.prompt]
                ]
            } else {
                messageContent = probe.prompt
            }
            body = [
                "model": configuration.targetModel.trimmingCharacters(in: .whitespacesAndNewlines),
                "max_tokens": maxTokens(for: probe),
                "stream": true,
                "messages": [["role": "user", "content": messageContent]]
            ]

        case .glmNative, .deepSeekNative, .qwenNative, .kimiNative, .geminiNative, .llamaNative:
            // Extension point: implement the official request and streaming schema here.
            throw ProviderError.unsupportedProtocol
        }

        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

    static func endpoint(for configuration: AuditConfiguration) throws -> URL {
        guard var components = URLComponents(
            string: configuration.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        ) else {
            throw ProviderError.invalidURL
        }
        var path = components.path
        while path.count > 1 && path.hasSuffix("/") {
            path.removeLast()
        }

        switch configuration.protocolKind {
        case .openAICompatible:
            if path.hasSuffix("/chat/completions") {
                break
            } else if path.hasSuffix("/v1") {
                path += "/chat/completions"
            } else {
                path += "/v1/chat/completions"
            }
        case .anthropicNative:
            if path.hasSuffix("/messages") {
                break
            } else if path.hasSuffix("/v1") {
                path += "/messages"
            } else {
                path += "/v1/messages"
            }
        case .glmNative, .deepSeekNative, .qwenNative, .kimiNative, .geminiNative, .llamaNative:
            throw ProviderError.unsupportedProtocol
        }

        components.path = path
        components.query = nil
        components.fragment = nil
        guard let url = components.url else {
            throw ProviderError.invalidURL
        }
        return url
    }

    private static func maxTokens(for probe: PreparedProbe) -> Int {
        switch probe.definition.kind {
        case .claudeNeedle, .kimiLongDocument: 128
        case .gptToolCalling: 256
        case .mathematics, .randomFingerprint, .deepSeekCodeReasoning: 256
        default: 768
        }
    }
}

protocol ProviderClient: Sendable {
    func execute(
        probe: PreparedProbe,
        configuration: AuditConfiguration
    ) async throws -> ProviderResponse
}

#if canImport(Darwin)
struct LiveProviderClient: ProviderClient, @unchecked Sendable {
    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    func execute(
        probe: PreparedProbe,
        configuration: AuditConfiguration
    ) async throws -> ProviderResponse {
        let request = try RequestFactory.makeRequest(configuration: configuration, probe: probe)
        let startedAt = Date()
        let (bytes, response) = try await session.bytes(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw ProviderError.invalidResponse
        }

        if !(200...299).contains(httpResponse.statusCode) {
            let data = try await collect(bytes)
            let body = String(data: data, encoding: .utf8) ?? "<非 UTF-8 响应>"
            throw ProviderError.httpStatus(httpResponse.statusCode, String(body.prefix(8_000)))
        }

        let contentType = httpResponse.value(forHTTPHeaderField: "Content-Type")?.lowercased() ?? ""
        if contentType.contains("text/event-stream") {
            return try await consumeStream(
                bytes,
                protocolKind: configuration.protocolKind,
                startedAt: startedAt
            )
        }

        let data = try await collect(bytes)
        let duration = Date().timeIntervalSince(startedAt)
        let raw = String(data: data, encoding: .utf8) ?? ""
        let json = try Self.decodeJSONObject(data)
        if let error = Self.remoteError(in: json) {
            throw ProviderError.remote(error)
        }

        switch configuration.protocolKind {
        case .openAICompatible:
            var accumulator = OpenAIAccumulator()
            try accumulator.consume(json)
            return accumulator.response(
                rawResponse: raw,
                firstTokenAt: startedAt + duration,
                totalDuration: duration
            )
        case .anthropicNative:
            var accumulator = AnthropicAccumulator()
            try accumulator.consumeCompleteMessage(json)
            return accumulator.response(
                rawResponse: raw,
                firstTokenAt: startedAt + duration,
                totalDuration: duration
            )
        case .glmNative, .deepSeekNative, .qwenNative, .kimiNative, .geminiNative, .llamaNative:
            throw ProviderError.unsupportedProtocol
        }
    }

    private func consumeStream(
        _ bytes: URLSession.AsyncBytes,
        protocolKind: APIProtocolKind,
        startedAt: Date
    ) async throws -> ProviderResponse {
        var sse = SSEParser()
        var rawEvents: [String] = []
        var openAI = OpenAIAccumulator()
        var anthropic = AnthropicAccumulator()
        var firstTokenAt: Date?

        func consume(_ event: String) throws {
            rawEvents.append(event)
            guard event != "[DONE]" else { return }
            let json = try Self.decodeJSONObject(Data(event.utf8))
            if let error = Self.remoteError(in: json) {
                throw ProviderError.remote(error)
            }

            let oldContentLength: Int
            let oldArgumentsLength: Int
            switch protocolKind {
            case .openAICompatible:
                oldContentLength = openAI.content.count
                oldArgumentsLength = openAI.toolCalls.values.reduce(0) { $0 + $1.arguments.count }
                try openAI.consume(json)
            case .anthropicNative:
                oldContentLength = anthropic.content.count
                oldArgumentsLength = 0
                try anthropic.consumeStreamEvent(json)
            case .glmNative, .deepSeekNative, .qwenNative, .kimiNative, .geminiNative, .llamaNative:
                throw ProviderError.unsupportedProtocol
            }

            let newContentLength = protocolKind == .openAICompatible ? openAI.content.count : anthropic.content.count
            let newArgumentsLength = protocolKind == .openAICompatible
                ? openAI.toolCalls.values.reduce(0) { $0 + $1.arguments.count }
                : 0
            if firstTokenAt == nil && (newContentLength > oldContentLength || newArgumentsLength > oldArgumentsLength) {
                firstTokenAt = Date()
            }
        }

        for try await line in bytes.lines {
            if let event = sse.push(line: line) {
                try consume(event)
            }
        }
        if let event = sse.finish() {
            try consume(event)
        }

        let duration = Date().timeIntervalSince(startedAt)
        let raw = rawEvents.joined(separator: "\n")
        switch protocolKind {
        case .openAICompatible:
            return openAI.response(rawResponse: raw, firstTokenAt: firstTokenAt, totalDuration: duration)
        case .anthropicNative:
            return anthropic.response(rawResponse: raw, firstTokenAt: firstTokenAt, totalDuration: duration)
        case .glmNative, .deepSeekNative, .qwenNative, .kimiNative, .geminiNative, .llamaNative:
            throw ProviderError.unsupportedProtocol
        }
    }

    private func collect(_ bytes: URLSession.AsyncBytes) async throws -> Data {
        var data = Data()
        for try await byte in bytes {
            data.append(byte)
        }
        return data
    }

    private static func decodeJSONObject(_ data: Data) throws -> [String: Any] {
        guard let object = try? JSONSerialization.jsonObject(with: data),
              let dictionary = object as? [String: Any] else {
            throw ProviderError.invalidResponse
        }
        return dictionary
    }

    private static func remoteError(in json: [String: Any]) -> String? {
        guard let error = json["error"] else { return nil }
        if let message = error as? String {
            return message
        }
        if let dictionary = error as? [String: Any] {
            return dictionary["message"] as? String ?? String(describing: dictionary)
        }
        return String(describing: error)
    }
}

private struct SSEParser {
    private var dataLines: [String] = []

    mutating func push(line: String) -> String? {
        if line.isEmpty {
            return emit()
        }
        if line.hasPrefix("data:") {
            let value = line.dropFirst(5)
            dataLines.append(value.hasPrefix(" ") ? String(value.dropFirst()) : String(value))
        }
        return nil
    }

    mutating func finish() -> String? {
        emit()
    }

    private mutating func emit() -> String? {
        guard !dataLines.isEmpty else { return nil }
        defer { dataLines.removeAll(keepingCapacity: true) }
        return dataLines.joined(separator: "\n")
    }
}

private struct OpenAIAccumulator {
    var content = ""
    var model: String?
    var inputTokens: Int?
    var outputTokens: Int?
    var toolCalls: [Int: ToolCall] = [:]

    mutating func consume(_ json: [String: Any]) throws {
        if let returnedModel = json["model"] as? String {
            model = returnedModel
        }
        if let usage = json["usage"] as? [String: Any] {
            inputTokens = usage["prompt_tokens"] as? Int ?? usage["input_tokens"] as? Int ?? inputTokens
            outputTokens = usage["completion_tokens"] as? Int ?? usage["output_tokens"] as? Int ?? outputTokens
        }
        guard let choices = json["choices"] as? [[String: Any]], let choice = choices.first else {
            return
        }
        let message = choice["delta"] as? [String: Any] ?? choice["message"] as? [String: Any]
        if let message {
            if let text = Self.text(from: message["content"]) {
                content += text
            }
            if let calls = message["tool_calls"] as? [[String: Any]] {
                consumeToolCalls(calls)
            }
        }
    }

    func response(rawResponse: String, firstTokenAt: Date?, totalDuration: TimeInterval) -> ProviderResponse {
        ProviderResponse(
            content: content,
            model: model,
            inputTokens: inputTokens,
            outputTokens: outputTokens,
            timeToFirstToken: firstTokenAt.map { max(0, totalDuration - Date().timeIntervalSince($0)) },
            totalDuration: totalDuration,
            rawResponse: rawResponse,
            toolCalls: toolCalls.keys.sorted().compactMap { toolCalls[$0] }
        )
    }

    private mutating func consumeToolCalls(_ calls: [[String: Any]]) {
        for (position, call) in calls.enumerated() {
            let index = call["index"] as? Int ?? position
            var accumulated = toolCalls[index] ?? ToolCall()
            if let function = call["function"] as? [String: Any] {
                if let name = function["name"] as? String {
                    accumulated.name += name
                }
                if let arguments = function["arguments"] as? String {
                    accumulated.arguments += arguments
                }
            }
            toolCalls[index] = accumulated
        }
    }

    private static func text(from value: Any?) -> String? {
        if let text = value as? String {
            return text
        }
        if let parts = value as? [[String: Any]] {
            return parts.compactMap { $0["text"] as? String }.joined()
        }
        return nil
    }
}

private struct AnthropicAccumulator {
    var content = ""
    var model: String?
    var inputTokens: Int?
    var outputTokens: Int?
    var citationCount = 0

    mutating func consumeCompleteMessage(_ json: [String: Any]) {
        model = json["model"] as? String ?? model
        if let usage = json["usage"] as? [String: Any] {
            inputTokens = usage["input_tokens"] as? Int ?? inputTokens
            outputTokens = usage["output_tokens"] as? Int ?? outputTokens
        }
        if let blocks = json["content"] as? [[String: Any]] {
            for block in blocks {
                consumeContentBlock(block)
            }
        }
    }

    mutating func consumeStreamEvent(_ json: [String: Any]) throws {
        guard let type = json["type"] as? String else { return }
        switch type {
        case "message_start":
            if let message = json["message"] as? [String: Any] {
                model = message["model"] as? String ?? model
                if let usage = message["usage"] as? [String: Any] {
                    inputTokens = usage["input_tokens"] as? Int ?? inputTokens
                    outputTokens = usage["output_tokens"] as? Int ?? outputTokens
                }
            }
        case "content_block_start":
            if let block = json["content_block"] as? [String: Any] {
                consumeContentBlock(block)
            }
        case "content_block_delta":
            if let delta = json["delta"] as? [String: Any] {
                if let text = delta["text"] as? String {
                    content += text
                }
                if let citations = delta["citations"] as? [[String: Any]] {
                    citationCount += citations.count
                }
                if delta["citation"] != nil {
                    citationCount += 1
                }
            }
        case "message_delta":
            if let usage = json["usage"] as? [String: Any] {
                outputTokens = usage["output_tokens"] as? Int ?? outputTokens
            }
        case "error":
            throw ProviderError.remote(json["error"].flatMap { String(describing: $0) } ?? "Anthropic stream error")
        default:
            break
        }
    }

    func response(rawResponse: String, firstTokenAt: Date?, totalDuration: TimeInterval) -> ProviderResponse {
        ProviderResponse(
            content: content,
            model: model,
            inputTokens: inputTokens,
            outputTokens: outputTokens,
            timeToFirstToken: firstTokenAt.map { max(0, totalDuration - Date().timeIntervalSince($0)) },
            totalDuration: totalDuration,
            rawResponse: rawResponse,
            citationCount: citationCount
        )
    }

    private mutating func consumeContentBlock(_ block: [String: Any]) {
        if let text = block["text"] as? String {
            content += text
        }
        if let citations = block["citations"] as? [[String: Any]] {
            citationCount += citations.count
        }
    }
}
#else
struct LiveProviderClient: ProviderClient, @unchecked Sendable {
    init(session: URLSession = .shared) {}

    func execute(
        probe: PreparedProbe,
        configuration: AuditConfiguration
    ) async throws -> ProviderResponse {
        throw ProviderError.networkUnavailable
    }
}
#endif

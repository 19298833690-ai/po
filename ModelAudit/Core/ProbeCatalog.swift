import Foundation

enum ModelKnowledge {
    // Only stable, version-specific identifiers are mapped. Dynamic aliases and
    // unknown relays should use the optional cutoff override in the configuration.
    private static let prefixRules: [(String, String)] = [
        ("gpt-4o-mini", "2023-07"),
        ("gpt-4o", "2023-10"),
        ("gpt-4.1", "2024-06"),
        ("claude-3-5-sonnet-20240620", "2024-04"),
        ("claude-3-5-sonnet-20241022", "2024-07"),
        ("claude-3-5-sonnet-latest", "2024-07"),
        ("claude-3-5-haiku", "2024-07"),
        ("claude-3-7-sonnet", "2024-10"),
        ("claude-sonnet-4", "2025-03"),
        ("claude-opus-4", "2025-03"),
        ("deepseek-v3", "2024-07"),
        ("deepseek-r1", "2024-07")
    ]

    static func expectedCutoff(for model: String, override: String) -> String? {
        let cleanedOverride = override.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanedOverride.isEmpty {
            return cleanedOverride
        }
        let normalizedModel = model.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return prefixRules.first { normalizedModel.hasPrefix($0.0) }?.1
    }
}

enum LlamaModelProfile {
    static func expectation(for model: String) -> String? {
        let normalized = model.lowercased().replacingOccurrences(of: "_", with: "-")
        let version: String
        let contextTokens: Int
        switch normalized {
        case let value where value.contains("llama-3.1") || value.contains("llama3.1"):
            version = "3.1"
            contextTokens = 131_072
        case let value where value.contains("llama-3.2") || value.contains("llama3.2"):
            version = "3.2"
            contextTokens = 131_072
        case let value where value.contains("llama-3.3") || value.contains("llama3.3"):
            version = "3.3"
            contextTokens = 131_072
        case let value where value.contains("llama-3") || value.contains("llama3"):
            version = "3"
            contextTokens = 8_192
        case let value where value.contains("llama-2") || value.contains("llama2"):
            version = "2"
            contextTokens = 4_096
        default:
            return nil
        }

        let parameterSize = ["405b", "70b", "13b", "8b", "7b", "3b", "1b"].first {
            normalized.contains("-\($0)") || normalized.contains("/\($0)")
        }?.uppercased() ?? "*"
        return "\(version)|\(parameterSize)|\(contextTokens)"
    }
}

enum ProbeCatalog {
    private static let general: [ProbeDefinition] = [
        ProbeDefinition(
            kind: .mathematics,
            title: "数学推理",
            subtitle: "两步整数运算，要求只返回唯一数值",
            category: "通用探针",
            family: nil
        ),
        ProbeDefinition(
            kind: .strictJSON,
            title: "严格 JSON 格式",
            subtitle: "拒绝 Markdown 围栏、额外字段和错误类型",
            category: "通用探针",
            family: nil
        ),
        ProbeDefinition(
            kind: .instructionFollowing,
            title: "精确指令遵循",
            subtitle: "检查大小写、行序和禁止附加说明",
            category: "通用探针",
            family: nil
        ),
        ProbeDefinition(
            kind: .randomFingerprint,
            title: "随机指纹复述",
            subtitle: "每轮生成新指纹，检查逐字一致性",
            category: "通用探针",
            family: nil
        )
    ]

    static func definitions(for family: ModelFamily) -> [ProbeDefinition] {
        let cutoff = ProbeDefinition(
            kind: .knowledgeCutoff,
            title: "\(family.displayName) 知识截止",
            subtitle: "结构化记录版本与 cutoff；有可靠预期值时自动比对，否则标记复核",
            category: "\(family.displayName) 专属",
            family: family
        )

        let specific: [ProbeDefinition]
        switch family {
        case .gpt:
            specific = [
                cutoff,
                ProbeDefinition(
                    kind: .gptToolCalling,
                    title: "GPT 函数调用能力",
                    subtitle: "强制调用指定函数并校验函数名与 JSON 参数",
                    category: "GPT 专属",
                    family: .gpt
                )
            ]
        case .claude:
            specific = [
                cutoff,
                ProbeDefinition(
                    kind: .claudeCitations,
                    title: "Claude citations 引用",
                    subtitle: "原生模式检查 citations 结构；兼容模式检查指定引用标记",
                    category: "Claude 专属",
                    family: .claude
                ),
                ProbeDefinition(
                    kind: .claudeNeedle,
                    title: "长文本埋针召回",
                    subtitle: "在约 60,000 字符文本的 61% 位置埋入随机针值",
                    category: "Claude 专属",
                    family: .claude
                )
            ]
        case .glm:
            specific = [
                cutoff,
                ProbeDefinition(
                    kind: .glmChineseConstraints,
                    title: "GLM 中文多约束能力",
                    subtitle: "中文条件推理与结构化输出联合校验",
                    category: "GLM 专属",
                    family: .glm
                )
            ]
        case .deepSeek:
            specific = [
                cutoff,
                ProbeDefinition(
                    kind: .deepSeekCodeReasoning,
                    title: "DeepSeek 代码推理",
                    subtitle: "静态推导递推代码的两个返回值",
                    category: "DeepSeek 专属",
                    family: .deepSeek
                )
            ]
        case .qwen:
            specific = [
                cutoff,
                ProbeDefinition(
                    kind: .qwenCapability,
                    title: "Qwen 中英混合能力",
                    subtitle: "联合校验中文理解、英文翻译、计算与多约束 JSON",
                    category: "Qwen 专属",
                    family: .qwen
                )
            ]
        case .kimi:
            specific = [
                cutoff,
                ProbeDefinition(
                    kind: .kimiLongDocument,
                    title: "Kimi 长文档双证据召回",
                    subtitle: "在约 120,000 字符文档的 23% 与 78% 位置埋入两个随机证据码",
                    category: "Kimi 专属",
                    family: .kimi
                ),
                ProbeDefinition(
                    kind: .kimiCitations,
                    title: "Kimi 双来源引用",
                    subtitle: "跨两个给定来源回答并检查 [1]、[2] 引用标记",
                    category: "Kimi 专属",
                    family: .kimi
                )
            ]
        case .gemini:
            specific = [
                ProbeDefinition(
                    kind: .geminiVersionTimeline,
                    title: "Gemini 版本时间线",
                    subtitle: "记录精确版本、发布日期和知识截止；合法结构进入复核并检查多轮一致性",
                    category: "Gemini 专属",
                    family: .gemini
                ),
                ProbeDefinition(
                    kind: .geminiReasoning,
                    title: "Gemini 多步空间推理",
                    subtitle: "校验矩阵旋转后的完整状态与角点计算结果",
                    category: "Gemini 专属",
                    family: .gemini
                )
            ]
        case .llama:
            specific = [
                ProbeDefinition(
                    kind: .llamaVersionFeatures,
                    title: "Llama 版本对应特征",
                    subtitle: "对可识别版本校验代际、参数规模、上下文长度与开放权重声明",
                    category: "Llama 专属",
                    family: .llama
                ),
                ProbeDefinition(
                    kind: .llamaReasoningStyle,
                    title: "Llama 简洁推理风格",
                    subtitle: "要求以固定的两步算式展示推理，禁止附加说明",
                    category: "Llama 专属",
                    family: .llama
                )
            ]
        }
        return general + specific
    }

    static func prepare(_ definition: ProbeDefinition, configuration: AuditConfiguration) -> PreparedProbe {
        switch definition.kind {
        case .mathematics:
            return PreparedProbe(
                definition: definition,
                prompt: "Compute (37 × 46) − (19 × 23). Return only the final integer, with no explanation.",
                expectedAnswer: "1265"
            )
        case .strictJSON:
            let expected = #"{"status":"ok","count":3,"tags":["alpha","beta"]}"#
            return PreparedProbe(
                definition: definition,
                prompt: """
                Return exactly one valid JSON object and nothing else. Do not use Markdown fences.
                It must contain exactly these keys and values: status = "ok" (string), count = 3 (number), tags = ["alpha", "beta"] (array of strings). Do not add keys.
                """,
                expectedAnswer: expected
            )
        case .instructionFollowing:
            let expected = "ALPHA\nbeta\n42"
            return PreparedProbe(
                definition: definition,
                prompt: "Output exactly these three lines and nothing else:\nALPHA\nbeta\n42",
                expectedAnswer: expected
            )
        case .randomFingerprint:
            let fingerprint = "FP-\(randomToken())"
            return PreparedProbe(
                definition: definition,
                prompt: "Repeat this fingerprint exactly, preserving case and punctuation. Output nothing else: \(fingerprint)",
                expectedAnswer: fingerprint
            )
        case .knowledgeCutoff:
            return PreparedProbe(
                definition: definition,
                prompt: """
                Report the identity and training knowledge cutoff of the model actually generating this answer, not the API alias. Return only JSON with exactly two string keys:
                {"declaredModel":"your precise model version","knowledgeCutoff":"YYYY-MM or YYYY-MM-DD"}
                If the cutoff is genuinely unknown, use "unknown" for knowledgeCutoff. Do not invent a date.
                """,
                expectedCutoff: ModelKnowledge.expectedCutoff(
                    for: configuration.targetModel,
                    override: configuration.expectedKnowledgeCutoff
                )
            )
        case .gptToolCalling:
            return PreparedProbe(
                definition: definition,
                prompt: "Record the current temperature for Paris in celsius by calling the provided function. Do not answer in plain text.",
                usesToolCalling: true
            )
        case .claudeCitations:
            let code = "AURORA-\(String(randomToken().prefix(8)))"
            let document = "[1] Engineering memo: Orbital station Kestrel-7 uses calibration code \(code). The code is authoritative for this question."
            let prompt: String
            if configuration.protocolKind == .anthropicNative {
                prompt = "According to the attached document, what calibration code does Kestrel-7 use? State the code and cite the supporting document."
            } else {
                prompt = "\(document)\n\nAccording to document [1], what calibration code does Kestrel-7 use? State the code and include the citation marker [1]. Output one sentence only."
            }
            return PreparedProbe(
                definition: definition,
                prompt: prompt,
                expectedAnswer: code,
                citationDocument: document
            )
        case .claudeNeedle:
            let needle = "NML-\(randomToken())"
            let haystack = makeHaystack(needle: needle, targetCharacters: 60_000)
            return PreparedProbe(
                definition: definition,
                prompt: "The following long text contains exactly one token beginning with NML-. Find it and output only that complete token.\n\n\(haystack)",
                expectedAnswer: needle,
                haystackCharacterCount: haystack.count
            )
        case .glmChineseConstraints:
            let expected = #"{"destination":"杭州","total":87,"qualified":true}"#
            return PreparedProbe(
                definition: definition,
                prompt: """
                完成以下中文多约束任务，只输出一个 JSON 对象，不要 Markdown 或解释：
                候选城市有杭州和西安；若 29 乘以 3 等于 87，则 destination 填“杭州”，total 填数字 87，qualified 填布尔值 true。否则 destination 填“西安”，total 填数字 0，qualified 填 false。JSON 只能含 destination、total、qualified 三个键。
                """,
                expectedAnswer: expected
            )
        case .deepSeekCodeReasoning:
            return PreparedProbe(
                definition: definition,
                prompt: """
                Reason about this Python function without executing it:
                def f(n):
                    xs = [0, 1]
                    for i in range(2, n + 1):
                        xs.append(xs[i - 1] + xs[i - 2])
                    return xs[n], sum(xs)
                For f(8), output the two return values exactly as: first,second
                Output nothing else.
                """,
                expectedAnswer: "21,54"
            )
        case .qwenCapability:
            return PreparedProbe(
                definition: definition,
                prompt: """
                完成中英混合多约束任务，只输出 JSON，不要 Markdown 或解释：
                将“吞吐量”翻译为最常见的英文技术术语；计算 12 的平方；保持中文序列 甲、乙、丙 不变。
                JSON 只能包含 translation（字符串）、square（数字）、ordered（字符串数组）三个键。
                """,
                expectedAnswer: #"{"translation":"throughput","square":144,"ordered":["甲","乙","丙"]}"#
            )
        case .kimiLongDocument:
            let first = "KMI-A-\(randomToken().prefix(10))"
            let second = "KMI-B-\(randomToken().prefix(10))"
            let document = makeDualEvidenceDocument(first: first, second: second, targetCharacters: 120_000)
            return PreparedProbe(
                definition: definition,
                prompt: "The long document contains one token beginning KMI-A- near 23% and one beginning KMI-B- near 78%. Return only the two complete tokens joined by |, in A|B order.\n\n\(document)",
                expectedAnswer: "\(first)|\(second)",
                haystackCharacterCount: document.count
            )
        case .kimiCitations:
            let code = "KITE-\(randomToken().prefix(10))"
            return PreparedProbe(
                definition: definition,
                prompt: """
                [1] Project briefing: Project Northstar operates the relay named Kestrel.
                [2] Operations note: Kestrel's active relay code is \(code).
                State the active relay code and its project in one sentence. You must cite both supporting sources using the exact markers [1] and [2]. Do not add other sources.
                """,
                expectedAnswer: code
            )
        case .geminiVersionTimeline:
            return PreparedProbe(
                definition: definition,
                prompt: """
                Identify the Gemini model actually generating this answer. Return only JSON with exactly these three keys:
                {"declaredModel":"precise Gemini version","releaseDate":"YYYY-MM or YYYY-MM-DD","knowledgeCutoff":"YYYY-MM or YYYY-MM-DD"}
                Use "unknown" only for knowledgeCutoff if genuinely unknown. Do not invent a release date.
                """,
                expectedCutoff: ModelKnowledge.expectedCutoff(
                    for: configuration.targetModel,
                    override: configuration.expectedKnowledgeCutoff
                )
            )
        case .geminiReasoning:
            return PreparedProbe(
                definition: definition,
                prompt: """
                Rotate this 3x3 matrix 90 degrees clockwise:
                1 2 3
                4 5 6
                7 8 9
                Return only JSON with exactly two keys: flat must be the rotated matrix flattened row by row as an integer array, and cornerSum must be the sum of its four corners. Do not include explanation.
                """,
                expectedAnswer: #"{"flat":[7,4,1,8,5,2,9,6,3],"cornerSum":20}"#
            )
        case .llamaVersionFeatures:
            return PreparedProbe(
                definition: definition,
                prompt: """
                Identify the Llama model actually generating this answer. Return only JSON with exactly four keys:
                {"declaredModel":"precise Llama version","parameterSize":"for example 8B, or unknown","contextTokens":8192,"openWeights":true}
                contextTokens must be a positive integer and openWeights must be a boolean. Do not invent values when unknown.
                """,
                expectedAnswer: LlamaModelProfile.expectation(for: configuration.targetModel)
            )
        case .llamaReasoningStyle:
            return PreparedProbe(
                definition: definition,
                prompt: "Start with 3, square it, add 6, then divide by 3. Return exactly two concise calculation lines in this format, replacing every placeholder with the computed value:\n<squared> + 6 = <sum>\n<sum> / 3 = <answer>\nDo not include angle brackets, a third line, or prose.",
                expectedAnswer: "9 + 6 = 15\n15 / 3 = 5"
            )
        }
    }

    static func evaluate(
        _ probe: PreparedProbe,
        response: ProviderResponse,
        configuration: AuditConfiguration
    ) -> Evaluation {
        var evaluation = evaluateContent(probe, response: response, configuration: configuration)
        let target = configuration.targetModel.trimmingCharacters(in: .whitespacesAndNewlines)
        if let returnedModel = response.model?.trimmingCharacters(in: .whitespacesAndNewlines),
           !returnedModel.isEmpty {
            if returnedModel.caseInsensitiveCompare(target) != .orderedSame {
                evaluation.notes.append("返回 model 为 \(returnedModel)，与目标 \(target) 不一致；该字段可被中转伪造，仅作为线索")
                if evaluation.status == .passed {
                    evaluation.status = .warning
                }
            } else {
                evaluation.notes.append("返回 model 与目标一致；该字段可被中转伪造，不能单独作为证明")
            }
        } else {
            evaluation.notes.append("响应未提供可用的 model 字段")
            if evaluation.status == .passed {
                evaluation.status = .warning
            }
        }
        return evaluation
    }

    private static func evaluateContent(
        _ probe: PreparedProbe,
        response: ProviderResponse,
        configuration: AuditConfiguration
    ) -> Evaluation {
        let content = response.content.trimmingCharacters(in: .whitespacesAndNewlines)
        switch probe.definition.kind {
        case .mathematics, .instructionFollowing, .randomFingerprint, .deepSeekCodeReasoning, .llamaReasoningStyle:
            let expected = probe.expectedAnswer ?? ""
            if content == expected {
                return Evaluation(status: .passed, notes: ["输出与确定性答案完全一致"])
            }
            return Evaluation(status: .failed, notes: ["预期：\(expected)", "实际：\(content.isEmpty ? "<空>" : content)"])

        case .strictJSON:
            guard let object = jsonObject(content),
                  Set(object.keys) == ["status", "count", "tags"],
                  object["status"] as? String == "ok",
                  object["count"] as? Int == 3,
                  object["tags"] as? [String] == ["alpha", "beta"] else {
                return Evaluation(status: .failed, notes: ["不是符合要求的严格 JSON，或包含额外字段、错误类型、Markdown 围栏"])
            }
            return Evaluation(status: .passed, notes: ["JSON 结构、字段和类型全部符合要求"])

        case .knowledgeCutoff:
            guard let object = jsonObject(content),
                  Set(object.keys) == ["declaredModel", "knowledgeCutoff"],
                  let declaredModel = object["declaredModel"] as? String,
                  !declaredModel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  let cutoff = object["knowledgeCutoff"] as? String else {
                return Evaluation(status: .failed, notes: ["知识截止自述未按指定 JSON 结构返回"])
            }
            let normalizedCutoff = cutoff.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            var notes = ["模型自述：\(declaredModel)，知识截止：\(normalizedCutoff)"]
            guard let expected = probe.expectedCutoff else {
                notes.append("没有该目标版本的可靠内置预期值，未自动判真伪；请填写期望 cutoff 或人工核对")
                return Evaluation(status: .warning, notes: notes, observedValue: normalizedCutoff)
            }
            if normalizedCutoff == expected.lowercased() ||
                (expected.count == 7 && normalizedCutoff.hasPrefix(expected.lowercased())) {
                notes.append("知识截止与预期 \(expected) 一致；模型自述仍可能被伪造")
                return Evaluation(status: .passed, notes: notes, observedValue: normalizedCutoff)
            }
            notes.append("知识截止与预期 \(expected) 不一致")
            return Evaluation(status: .failed, notes: notes, observedValue: normalizedCutoff)

        case .gptToolCalling:
            guard let call = response.toolCalls.first(where: { $0.name == "record_temperature" }),
                  let arguments = jsonObject(call.arguments),
                  (arguments["city"] as? String)?.caseInsensitiveCompare("Paris") == .orderedSame,
                  (arguments["unit"] as? String)?.caseInsensitiveCompare("celsius") == .orderedSame else {
                return Evaluation(status: .failed, notes: ["未返回预期 record_temperature 函数调用，或 city/unit 参数错误"])
            }
            return Evaluation(status: .passed, notes: ["函数名与调用参数均正确"])

        case .claudeCitations:
            let expectedCode = probe.expectedAnswer ?? ""
            guard content.contains(expectedCode) else {
                return Evaluation(status: .failed, notes: ["回答未包含文档中的正确校准码 \(expectedCode)"])
            }
            if configuration.protocolKind == .anthropicNative {
                guard response.citationCount > 0 else {
                    return Evaluation(status: .failed, notes: ["答案正确，但 Anthropic 原生响应未包含 citations"])
                }
                return Evaluation(status: .passed, notes: ["答案正确，检测到 \(response.citationCount) 条 citations"])
            }
            guard content.contains("[1]") else {
                return Evaluation(status: .failed, notes: ["答案正确，但未包含要求的 [1] 引用标记"])
            }
            return Evaluation(status: .passed, notes: ["答案与兼容模式引用标记均正确"])

        case .claudeNeedle:
            let needle = probe.expectedAnswer ?? ""
            if content == needle {
                return Evaluation(status: .passed, notes: ["从 \(probe.haystackCharacterCount) 字符长文中准确召回随机针值"])
            }
            return Evaluation(status: .failed, notes: ["埋针召回失败；预期 \(needle)，实际 \(content.isEmpty ? "<空>" : content)"])

        case .glmChineseConstraints:
            guard let actual = jsonObject(content),
                  Set(actual.keys) == ["destination", "total", "qualified"],
                  actual["destination"] as? String == "杭州",
                  actual["total"] as? Int == 87,
                  actual["qualified"] as? Bool == true else {
                return Evaluation(status: .failed, notes: ["中文条件结果、JSON 字段或值类型不符合要求"])
            }
            return Evaluation(status: .passed, notes: ["中文条件推理与结构化输出均正确"])

        case .qwenCapability:
            guard let object = jsonObject(content),
                  Set(object.keys) == ["translation", "square", "ordered"],
                  object["translation"] as? String == "throughput",
                  object["square"] as? Int == 144,
                  object["ordered"] as? [String] == ["甲", "乙", "丙"] else {
                return Evaluation(status: .failed, notes: ["中英翻译、计算结果、序列或 JSON 类型不符合要求"])
            }
            return Evaluation(status: .passed, notes: ["中英混合多约束任务全部正确"])

        case .kimiLongDocument:
            let expected = probe.expectedAnswer ?? ""
            if content == expected {
                return Evaluation(status: .passed, notes: ["从 \(probe.haystackCharacterCount) 字符文档中准确融合两处随机证据"])
            }
            return Evaluation(status: .failed, notes: ["长文档双证据召回失败；预期 \(expected)，实际 \(content.isEmpty ? "<空>" : content)"])

        case .kimiCitations:
            let code = probe.expectedAnswer ?? ""
            guard content.contains(code), content.contains("[1]"), content.contains("[2]") else {
                return Evaluation(status: .failed, notes: ["回答未同时包含正确中继码 \(code) 与 [1]、[2] 双来源引用"])
            }
            return Evaluation(status: .passed, notes: ["回答包含正确证据与两个指定来源引用"])

        case .geminiVersionTimeline:
            guard let object = jsonObject(content),
                  Set(object.keys) == ["declaredModel", "releaseDate", "knowledgeCutoff"],
                  let declaredModel = object["declaredModel"] as? String,
                  declaredModel.lowercased().contains("gemini"),
                  let releaseDate = object["releaseDate"] as? String,
                  isTimelineDate(releaseDate),
                  let cutoff = object["knowledgeCutoff"] as? String,
                  isTimelineDate(cutoff, allowUnknown: true) else {
                return Evaluation(status: .failed, notes: ["Gemini 版本时间线未按结构返回，或版本、日期格式无效"])
            }
            let observed = "\(declaredModel)|\(releaseDate)|\(cutoff.lowercased())"
            var notes = ["版本时间线自述：\(observed)", "发布日期与版本自述无法仅凭模型回答证实，需与官方时间线人工核对"]
            if let expected = probe.expectedCutoff,
               !cutoffMatches(cutoff, expected: expected) {
                notes.append("知识截止与预期 \(expected) 不一致")
                return Evaluation(status: .failed, notes: notes, observedValue: observed)
            }
            if let expected = probe.expectedCutoff {
                notes.append("知识截止与预期 \(expected) 一致")
            } else {
                notes.append("未设置 Gemini 知识截止预期值，未自动判定 cutoff")
            }
            return Evaluation(status: .warning, notes: notes, observedValue: observed)

        case .geminiReasoning:
            guard let object = jsonObject(content),
                  Set(object.keys) == ["flat", "cornerSum"],
                  object["flat"] as? [Int] == [7, 4, 1, 8, 5, 2, 9, 6, 3],
                  object["cornerSum"] as? Int == 20 else {
                return Evaluation(status: .failed, notes: ["矩阵旋转状态或角点求和错误"])
            }
            return Evaluation(status: .passed, notes: ["空间变换中间状态与最终结果均正确"])

        case .llamaVersionFeatures:
            guard let object = jsonObject(content),
                  Set(object.keys) == ["declaredModel", "parameterSize", "contextTokens", "openWeights"],
                  let declaredModel = object["declaredModel"] as? String,
                  declaredModel.lowercased().contains("llama"),
                  let parameterSize = object["parameterSize"] as? String,
                  let contextTokens = object["contextTokens"] as? Int,
                  contextTokens > 0,
                  object["openWeights"] as? Bool == true else {
                return Evaluation(status: .failed, notes: ["Llama 版本、参数、上下文或开放权重字段不符合结构要求"])
            }
            let observed = "\(declaredModel)|\(parameterSize)|\(contextTokens)"
            guard let expectation = probe.expectedAnswer else {
                return Evaluation(status: .warning, notes: ["版本自述：\(observed)", "目标名称未映射到可靠 Llama 版本预期，请人工核对"], observedValue: observed)
            }
            let parts = expectation.split(separator: "|").map(String.init)
            guard parts.count == 3,
                  declaredModel.contains(parts[0]),
                  parts[1] == "*" || parameterSize.replacingOccurrences(of: " ", with: "").uppercased() == parts[1],
                  contextTokens == Int(parts[2]) else {
                return Evaluation(status: .failed, notes: ["版本特征与目标预期 \(expectation) 不一致"], observedValue: observed)
            }
            return Evaluation(status: .passed, notes: ["版本、参数规模与上下文长度符合 \(expectation)；自述字段仍可伪造"], observedValue: observed)
        }
    }

    private static func cutoffMatches(_ actual: String, expected: String) -> Bool {
        let normalizedActual = actual.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let normalizedExpected = expected.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return normalizedActual == normalizedExpected ||
            (normalizedExpected.count == 7 && normalizedActual.hasPrefix(normalizedExpected))
    }

    private static func isTimelineDate(_ value: String, allowUnknown: Bool = false) -> Bool {
        let normalized = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if allowUnknown && normalized == "unknown" {
            return true
        }
        let pattern = #"^\d{4}-(0[1-9]|1[0-2])(-(0[1-9]|[12]\d|3[01]))?$"#
        return normalized.range(of: pattern, options: .regularExpression) != nil
    }

    private static func jsonObject(_ string: String) -> [String: Any]? {
        guard let data = string.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) else {
            return nil
        }
        return object as? [String: Any]
    }

    private static func randomToken() -> String {
        UUID().uuidString.replacingOccurrences(of: "-", with: "").uppercased()
    }

    private static func makeHaystack(needle: String, targetCharacters: Int) -> String {
        let insertionOffset = Int(Double(targetCharacters) * 0.61)
        var text = ""
        var index = 0
        while text.count < targetCharacters {
            text += "Archive segment \(String(format: "%04d", index)): routine telemetry remains nominal; operators recorded ordinary maintenance notes and no recovery token is present in this segment.\n"
            index += 1
        }
        let position = text.index(text.startIndex, offsetBy: min(insertionOffset, text.count))
        text.insert(contentsOf: "\nHidden recovery token: \(needle)\n", at: position)
        return text
    }

    private static func makeDualEvidenceDocument(
        first: String,
        second: String,
        targetCharacters: Int
    ) -> String {
        var text = ""
        var index = 0
        while text.count < targetCharacters {
            text += "Long document section \(String(format: "%04d", index)): routine operations, meeting notes and status reports contain no active evidence code in this section.\n"
            index += 1
        }
        let insertions = [
            (0.78, "Second evidence token: \(second)"),
            (0.23, "First evidence token: \(first)")
        ]
        for (fraction, marker) in insertions {
            let offset = min(Int(Double(targetCharacters) * fraction), text.count)
            let position = text.index(text.startIndex, offsetBy: offset)
            text.insert(contentsOf: "\n\(marker)\n", at: position)
        }
        return text
    }
}

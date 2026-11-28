import Foundation

enum ReportAnalyzer {
    static func suspicions(results: [ProbeResult], configuration: AuditConfiguration) -> [Suspicion] {
        var items: [Suspicion] = []
        let target = configuration.targetModel.trimmingCharacters(in: .whitespacesAndNewlines)

        let mismatches = results.filter { result in
            guard let model = result.response?.model?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !model.isEmpty else { return false }
            return model.caseInsensitiveCompare(target) != .orderedSame
        }
        if !mismatches.isEmpty {
            let models = Set(mismatches.compactMap { $0.response?.model }).sorted().joined(separator: ", ")
            items.append(Suspicion(
                title: "返回 model 与目标不一致",
                detail: "\(mismatches.count) 次响应返回 \(models)，目标为 \(target)。中转可以伪造此字段，此项仅作为线索。"
            ))
        }

        addFailureSuspicion(
            for: .mathematics,
            title: "数学推理校验未通过",
            results: results,
            items: &items
        )
        addFailureSuspicion(
            for: .strictJSON,
            title: "严格 JSON 格式校验未通过",
            results: results,
            items: &items
        )
        addFailureSuspicion(
            for: .instructionFollowing,
            title: "精确指令遵循校验未通过",
            results: results,
            items: &items
        )

        let needleFailures = results.filter {
            ($0.probe.definition.kind == .claudeNeedle || $0.probe.definition.kind == .kimiLongDocument) &&
            $0.evaluation.status == .failed
        }
        if !needleFailures.isEmpty {
            let rounds = needleFailures.map { String($0.round) }.joined(separator: ", ")
            items.append(Suspicion(
                title: "长上下文埋针召回失败",
                detail: "第 \(rounds) 轮未准确召回随机针值。长上下文失败可能来自截断、路由或能力不足，需结合其他探针判断。"
            ))
        }

        let grouped = Dictionary(grouping: results, by: { $0.probe.definition.id })
        for id in grouped.keys.sorted() {
            guard let group = grouped[id], let title = group.first?.probe.definition.title else { continue }
            let statuses = Set(group.map { $0.evaluation.status })
            if statuses.contains(.passed) && statuses.contains(.failed) {
                let passedRounds = group.filter { $0.evaluation.status == .passed }.map { String($0.round) }
                let failedRounds = group.filter { $0.evaluation.status == .failed }.map { String($0.round) }
                items.append(Suspicion(
                    title: "疑似间歇路由掺水：\(title)",
                    detail: "同一探针通过轮次为 \(passedRounds.joined(separator: ", "))，失败轮次为 \(failedRounds.joined(separator: ", "))。时好时坏是疑点，不足以单独证明中转换模型。"
                ))
            }
        }

        let cutoffValues = Set(results.compactMap { result in
            result.probe.definition.kind == .knowledgeCutoff ? result.evaluation.observedValue : nil
        })
        if cutoffValues.count > 1 {
            items.append(Suspicion(
                title: "多轮知识截止自述不一致",
                detail: "不同轮次返回：\(cutoffValues.sorted().joined(separator: ", "))。可能是路由变化，也可能是模型自述不稳定。"
            ))
        }

        let timelineValues = Set(results.compactMap { result in
            result.probe.definition.kind == .geminiVersionTimeline ? result.evaluation.observedValue : nil
        })
        if timelineValues.count > 1 {
            items.append(Suspicion(
                title: "多轮 Gemini 版本时间线自述不一致",
                detail: "不同轮次返回：\(timelineValues.sorted().joined(separator: ", "))。可能是路由变化，也可能是模型自述不稳定。"
            ))
        }

        let specificFailures = results.filter {
            $0.probe.definition.family != nil &&
            $0.probe.definition.kind != .knowledgeCutoff &&
            $0.probe.definition.kind != .claudeNeedle &&
            $0.probe.definition.kind != .kimiLongDocument &&
            $0.evaluation.status == .failed
        }
        if !specificFailures.isEmpty {
            let names = Set(specificFailures.map { $0.probe.definition.title }).sorted().joined(separator: "、")
            items.append(Suspicion(
                title: "模型专属能力探针未通过",
                detail: names
            ))
        }

        let errors = results.filter { $0.evaluation.status == .error }
        if !errors.isEmpty {
            let messages = Array(Set(errors.compactMap { $0.errorMessage })).sorted().prefix(3)
            items.append(Suspicion(
                title: "部分请求失败，结果不完整",
                detail: "共 \(errors.count) 次请求错误：\(messages.joined(separator: "；"))。网络或协议错误本身不是换模型证据。"
            ))
        }
        return items
    }

    private static func addFailureSuspicion(
        for kind: ProbeKind,
        title: String,
        results: [ProbeResult],
        items: inout [Suspicion]
    ) {
        let failures = results.filter { $0.probe.definition.kind == kind && $0.evaluation.status == .failed }
        guard !failures.isEmpty else { return }
        items.append(Suspicion(
            title: title,
            detail: "失败轮次：\(failures.map { String($0.round) }.joined(separator: ", "))"
        ))
    }
}

enum ReportGenerator {
    static func text(
        configuration: AuditConfiguration,
        results: [ProbeResult],
        suspicions: [Suspicion],
        generatedAt: Date = Date()
    ) -> String {
        let summary = RunSummary(results: results)
        var lines: [String] = [
            "AI 中转站模型纯度检测报告",
            "================================",
            "生成时间：\(timestamp(generatedAt))",
            "目标模型：\(configuration.targetModel)",
            "模型类型：\(configuration.modelFamily.displayName)",
            "协议：\(configuration.protocolKind.displayName)",
            "Base：\(configuration.baseURL)",
            "配置轮次：\(configuration.rounds)",
            "完成结果：\(summary.total)",
            "通过：\(summary.passed)；未通过：\(summary.failed)；需复核：\(summary.warnings)；请求错误：\(summary.errors)",
            "平均 TTFT：\(seconds(summary.averageTTFT))",
            "平均总耗时：\(seconds(summary.averageDuration))",
            "API Key：未写入报告",
            "",
            "说明：本报告用于发现疑点，不能从数学意义上证明上游真实模型。model 字段与知识截止自述都可能被伪造。",
            "",
            "自动疑点判断",
            "--------------------------------"
        ]

        if suspicions.isEmpty {
            lines.append(results.isEmpty ? "尚无测试结果。" : "未发现内置规则疑点；这不代表模型一定为真。")
        } else {
            for (index, suspicion) in suspicions.enumerated() {
                lines.append("\(index + 1). \(suspicion.title)")
                lines.append("   \(suspicion.detail)")
            }
        }

        lines += ["", "逐项结果", "--------------------------------"]
        for result in results {
            lines.append("")
            lines.append("[第 \(result.round) 轮] \(result.probe.definition.title) — \(result.evaluation.status.displayName)")
            lines.append("类别：\(result.probe.definition.category)")
            lines.append("说明：\(result.probe.definition.subtitle)")
            lines.append("时间：\(timestamp(result.timestamp))")
            if let response = result.response {
                lines.append("TTFT：\(seconds(response.timeToFirstToken))")
                lines.append("总耗时：\(seconds(response.totalDuration))")
                lines.append("返回 model：\(response.model ?? "未提供")")
                lines.append("输入 tokens：\(response.inputTokens.map(String.init) ?? "未提供")")
                lines.append("输出 tokens：\(response.outputTokens.map(String.init) ?? "未提供")")
                if response.citationCount > 0 {
                    lines.append("citations 数量：\(response.citationCount)")
                }
                if !response.toolCalls.isEmpty {
                    lines.append("tool calls：")
                    for call in response.toolCalls {
                        lines.append("  \(call.name)(\(call.arguments))")
                    }
                }
            }
            if !result.evaluation.notes.isEmpty {
                lines.append("判定细节：")
                lines.append(contentsOf: result.evaluation.notes.map { "  - \($0)" })
            }
            if let error = result.errorMessage {
                lines.append("报错：\(error)")
            }
            lines.append("探针输入：")
            if [.claudeNeedle, .kimiLongDocument].contains(result.probe.definition.kind) {
                lines.append("  <长文省略，共 \(result.probe.haystackCharacterCount) 字符；针值 \(result.probe.expectedAnswer ?? "未知")>")
            } else {
                lines.append(result.probe.prompt)
            }
            lines.append("原始返回内容：")
            lines.append(result.response?.content.isEmpty == false ? result.response!.content : "<空>")
            if let raw = result.response?.rawResponse, !raw.isEmpty {
                lines.append("原始协议响应：")
                lines.append(raw)
            }
        }
        return lines.joined(separator: "\n")
    }

    private static func timestamp(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }

    private static func seconds(_ value: TimeInterval?) -> String {
        guard let value else { return "未测得" }
        return String(format: "%.3f s", value)
    }
}

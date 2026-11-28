import SwiftUI

struct ContentView: View {
    @StateObject private var model = AuditViewModel()

    var body: some View {
        NavigationStack {
            List {
                configurationSection
                runSection
                summarySection
                logSection
                resultSection

                Section {
                    Text("检测用于发现掺水疑点，无法绝对证明上游模型。model 字段和模型自述均可能被伪造。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("AI 中转纯度检测")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    ShareLink(item: model.reportText) {
                        Label("导出文本报告", systemImage: "square.and.arrow.up")
                    }
                    .disabled(model.results.isEmpty)
                }
            }
            .alert("无法开始检测", isPresented: validationAlertPresented) {
                Button("知道了", role: .cancel) {
                    model.validationMessage = nil
                }
            } message: {
                Text(model.validationMessage ?? "")
            }
        }
    }

    private var validationAlertPresented: Binding<Bool> {
        Binding(
            get: { model.validationMessage != nil },
            set: { if !$0 { model.validationMessage = nil } }
        )
    }

    private var configurationSection: some View {
        Section {
            Picker("模型类型", selection: $model.configuration.modelFamily) {
                ForEach(ModelFamily.allCases) { family in
                    Text(family.displayName).tag(family)
                }
            }
            Picker("请求协议", selection: $model.configuration.protocolKind) {
                ForEach(APIProtocolKind.allCases) { item in
                    Text(item.displayName)
                        .tag(item)
                        .disabled(!item.isImplemented)
                }
            }
            TextField("Base 地址", text: $model.configuration.baseURL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
            SecureField("API Key", text: $model.configuration.apiKey)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            TextField("目标模型，例如 \(model.configuration.modelFamily.suggestedModel)", text: $model.configuration.targetModel)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Stepper("测试轮次：\(model.configuration.rounds)", value: $model.configuration.rounds, in: 1...10)
            TextField("期望 cutoff（可选，YYYY-MM）", text: $model.configuration.expectedKnowledgeCutoff)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.numbersAndPunctuation)
        } header: {
            Text("检测配置")
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                Text(model.configuration.protocolKind.baseAddressHint)
                Text("cutoff 留空时使用少量可靠版本映射；未知版本只记录自述并检查多轮一致性。填写期望日期可启用自动比对。")
                Text("已允许 HTTP 仅用于测试中转。明文 HTTP 会泄露 API Key 与测试内容，请优先使用可信 HTTPS。")
            }
        }
        .disabled(model.isRunning)
    }

    private var runSection: some View {
        Section {
            if model.isRunning {
                VStack(alignment: .leading, spacing: 10) {
                    ProgressView(value: model.progress) {
                        Text(model.currentActivity)
                            .font(.callout)
                    }
                    Text("已完成 \(model.completedSteps)/\(model.totalSteps)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button("取消检测", role: .destructive, action: model.cancel)
                }
            } else {
                Button(action: model.start) {
                    Label("开始检测", systemImage: "play.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                if !model.results.isEmpty || !model.logs.isEmpty {
                    Button("清空结果", action: model.clear)
                }
            }
        }
    }

    private var summarySection: some View {
        Section("汇总结果") {
            if model.summary.total == 0 {
                Text(model.isRunning ? "等待首个探针返回" : "尚未运行检测")
                    .foregroundStyle(.secondary)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 68))], spacing: 12) {
                    SummaryValue(title: "通过", value: model.summary.passed, color: .green)
                    SummaryValue(title: "未通过", value: model.summary.failed, color: .red)
                    SummaryValue(title: "需复核", value: model.summary.warnings, color: .orange)
                    SummaryValue(title: "错误", value: model.summary.errors, color: .secondary)
                }
                .padding(.vertical, 4)

                if let ttft = model.summary.averageTTFT {
                    LabeledContent("平均 TTFT", value: String(format: "%.3f s", ttft))
                }
                if let duration = model.summary.averageDuration {
                    LabeledContent("平均总耗时", value: String(format: "%.3f s", duration))
                }

                if model.suspicions.isEmpty && !model.isRunning {
                    Label("未发现内置规则疑点，但不代表模型一定为真", systemImage: "checkmark.circle")
                        .foregroundStyle(.green)
                } else {
                    ForEach(model.suspicions) { suspicion in
                        Label {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(suspicion.title)
                                    .fontWeight(.medium)
                                Text(suspicion.detail)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: "exclamationmark.triangle")
                                .foregroundStyle(.orange)
                        }
                        .padding(.vertical, 3)
                    }
                }
            }
        }
    }

    private var logSection: some View {
        Section("实时测试日志") {
            if model.logs.isEmpty {
                Text("请求开始后会在此实时更新")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(Array(model.logs.suffix(100))) { entry in
                    HStack(alignment: .top, spacing: 8) {
                        Text(entry.timestamp, style: .time)
                            .foregroundStyle(.secondary)
                        Text(entry.message)
                            .foregroundStyle(color(for: entry.level))
                            .textSelection(.enabled)
                    }
                    .font(.system(.caption, design: .monospaced))
                }
            }
        }
    }

    private var resultSection: some View {
        Section("逐项结果（\(model.results.count)）") {
            ForEach(model.results) { result in
                NavigationLink {
                    ResultDetailView(result: result)
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("第 \(result.round) 轮 · \(result.probe.definition.title)")
                            Text(result.probe.definition.category)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        StatusBadge(status: result.evaluation.status)
                    }
                }
            }
        }
    }

    private func color(for level: LogLevel) -> Color {
        switch level {
        case .info: .primary
        case .success: .green
        case .failure: .red
        }
    }
}

private struct SummaryValue: View {
    let title: String
    let value: Int
    let color: Color

    var body: some View {
        VStack(spacing: 3) {
            Text("\(value)")
                .font(.title2)
                .fontWeight(.semibold)
                .foregroundStyle(color)
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

private struct StatusBadge: View {
    let status: ProbeStatus

    var body: some View {
        Text(status.displayName)
            .font(.caption)
            .fontWeight(.medium)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(color.opacity(0.12), in: Capsule())
            .foregroundStyle(color)
    }

    private var color: Color {
        switch status {
        case .passed: .green
        case .failed: .red
        case .warning: .orange
        case .error: .secondary
        }
    }
}

private struct ResultDetailView: View {
    let result: ProbeResult

    var body: some View {
        List {
            Section("判定") {
                HStack {
                    Text("状态")
                    Spacer()
                    StatusBadge(status: result.evaluation.status)
                }
                LabeledContent("轮次", value: "第 \(result.round) 轮")
                LabeledContent("探针", value: result.probe.definition.title)
                ForEach(Array(result.evaluation.notes.enumerated()), id: \.offset) { _, note in
                    Text(note)
                        .font(.callout)
                        .textSelection(.enabled)
                }
                if let error = result.errorMessage {
                    Text(error)
                        .foregroundStyle(.red)
                        .textSelection(.enabled)
                }
            }

            if let response = result.response {
                Section("采集指标") {
                    LabeledContent("TTFT", value: seconds(response.timeToFirstToken))
                    LabeledContent("总耗时", value: seconds(response.totalDuration))
                    LabeledContent("返回 model", value: response.model ?? "未提供")
                    LabeledContent("输入 tokens", value: response.inputTokens.map(String.init) ?? "未提供")
                    LabeledContent("输出 tokens", value: response.outputTokens.map(String.init) ?? "未提供")
                    if response.citationCount > 0 {
                        LabeledContent("citations", value: "\(response.citationCount)")
                    }
                }

                if !response.toolCalls.isEmpty {
                    Section("Tool calls") {
                        ForEach(Array(response.toolCalls.enumerated()), id: \.offset) { _, call in
                            Text("\(call.name)(\(call.arguments))")
                                .font(.system(.caption, design: .monospaced))
                                .textSelection(.enabled)
                        }
                    }
                }

                Section("原始返回内容") {
                    Text(response.content.isEmpty ? "<空>" : response.content)
                        .font(.system(.callout, design: .monospaced))
                        .textSelection(.enabled)
                }

                if !response.rawResponse.isEmpty {
                    Section("原始协议响应") {
                        Text(response.rawResponse)
                            .font(.system(.caption, design: .monospaced))
                            .textSelection(.enabled)
                    }
                }
            }

            Section("探针输入") {
                if [.claudeNeedle, .kimiLongDocument].contains(result.probe.definition.kind) {
                    Text("长文已省略：\(result.probe.haystackCharacterCount) 字符，针值 \(result.probe.expectedAnswer ?? "未知")")
                } else {
                    Text(result.probe.prompt)
                        .textSelection(.enabled)
                }
            }
        }
        .navigationTitle(result.probe.definition.title)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func seconds(_ value: TimeInterval?) -> String {
        guard let value else { return "未测得" }
        return String(format: "%.3f s", value)
    }
}

import Foundation
import SwiftUI

@MainActor
final class AuditViewModel: ObservableObject {
    @Published var configuration = AuditConfiguration()
    @Published private(set) var results: [ProbeResult] = []
    @Published private(set) var logs: [LogEntry] = []
    @Published private(set) var suspicions: [Suspicion] = []
    @Published private(set) var isRunning = false
    @Published private(set) var completedSteps = 0
    @Published private(set) var totalSteps = 0
    @Published private(set) var currentActivity = ""
    @Published var validationMessage: String?

    private let engine: AuditEngine
    private var activeTask: Task<Void, Never>?

    init(engine: AuditEngine = AuditEngine()) {
        self.engine = engine
    }

    var summary: RunSummary {
        RunSummary(results: results)
    }

    var reportText: String {
        ReportGenerator.text(
            configuration: configuration,
            results: results,
            suspicions: suspicions
        )
    }

    var progress: Double {
        guard totalSteps > 0 else { return 0 }
        return Double(completedSteps) / Double(totalSteps)
    }

    func start() {
        do {
            try configuration.validate()
        } catch {
            validationMessage = error.localizedDescription
            return
        }

        activeTask?.cancel()
        results.removeAll()
        logs.removeAll()
        suspicions.removeAll()
        completedSteps = 0
        currentActivity = "准备检测"
        totalSteps = configuration.rounds * ProbeCatalog.definitions(for: configuration.modelFamily).count
        isRunning = true
        validationMessage = nil
        appendLog("开始检测：\(configuration.targetModel)，\(configuration.rounds) 轮，共 \(totalSteps) 个请求")

        let snapshot = configuration
        activeTask = Task { [weak self] in
            guard let self else { return }
            do {
                _ = try await self.engine.run(
                    configuration: snapshot,
                    onEvent: { @MainActor [weak self] event in
                        self?.handle(event)
                    }
                )
                self.finish(message: "检测完成")
            } catch {
                if Task.isCancelled || error is CancellationError {
                    self.finish(message: "检测已取消，保留已完成的 \(self.results.count) 条结果")
                } else {
                    self.appendLog("检测中止：\(error.localizedDescription)", level: .failure)
                    self.finish(message: nil)
                }
            }
        }
    }

    func cancel() {
        guard isRunning else { return }
        activeTask?.cancel()
        appendLog("已请求取消，正在停止当前网络请求")
    }

    func clear() {
        guard !isRunning else { return }
        results.removeAll()
        logs.removeAll()
        suspicions.removeAll()
        completedSteps = 0
        totalSteps = 0
        currentActivity = ""
    }

    private func handle(_ event: AuditEvent) {
        switch event {
        case let .started(round, totalRounds, probe, step, totalSteps):
            currentActivity = "第 \(round)/\(totalRounds) 轮 · \(probe.title) · \(step)/\(totalSteps)"
            appendLog("第 \(round) 轮开始：\(probe.title)")

        case let .completed(result):
            results.append(result)
            completedSteps += 1
            let title = result.probe.definition.title
            let level: LogLevel = result.evaluation.status == .passed ? .success :
                (result.evaluation.status == .warning ? .info : .failure)
            if let response = result.response {
                let ttft = response.timeToFirstToken.map { String(format: "%.3f s", $0) } ?? "未测得"
                let duration = String(format: "%.3f s", response.totalDuration)
                appendLog(
                    "\(title)：\(result.evaluation.status.displayName)；TTFT \(ttft)，总耗时 \(duration)，model \(response.model ?? "未提供")",
                    level: level
                )
            } else {
                appendLog("\(title)：\(result.errorMessage ?? "未知错误")", level: .failure)
            }
        }
    }

    private func finish(message: String?) {
        suspicions = ReportAnalyzer.suspicions(results: results, configuration: configuration)
        if let message {
            appendLog(message, level: suspicions.isEmpty ? .success : .failure)
        }
        currentActivity = ""
        isRunning = false
        activeTask = nil
    }

    private func appendLog(_ message: String, level: LogLevel = .info) {
        logs.append(LogEntry(message: message, level: level))
        if logs.count > 300 {
            logs.removeFirst(logs.count - 300)
        }
    }
}

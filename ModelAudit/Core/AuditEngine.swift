import Foundation

enum AuditEvent: Sendable {
    case started(
        round: Int,
        totalRounds: Int,
        probe: ProbeDefinition,
        step: Int,
        totalSteps: Int
    )
    case completed(ProbeResult)
}

struct AuditEngine: Sendable {
    private let client: any ProviderClient

    init(client: any ProviderClient = LiveProviderClient()) {
        self.client = client
    }

    func run(
        configuration: AuditConfiguration,
        onEvent: @Sendable (AuditEvent) async -> Void
    ) async throws -> [ProbeResult] {
        try configuration.validate()
        let definitions = ProbeCatalog.definitions(for: configuration.modelFamily)
        let totalSteps = configuration.rounds * definitions.count
        var results: [ProbeResult] = []

        for round in 1...configuration.rounds {
            for (offset, definition) in definitions.enumerated() {
                try Task.checkCancellation()
                let step = (round - 1) * definitions.count + offset + 1
                await onEvent(.started(
                    round: round,
                    totalRounds: configuration.rounds,
                    probe: definition,
                    step: step,
                    totalSteps: totalSteps
                ))

                let prepared = ProbeCatalog.prepare(definition, configuration: configuration)
                do {
                    let response = try await client.execute(probe: prepared, configuration: configuration)
                    let evaluation = ProbeCatalog.evaluate(prepared, response: response, configuration: configuration)
                    let result = ProbeResult(
                        round: round,
                        probe: prepared,
                        response: response,
                        evaluation: evaluation
                    )
                    results.append(result)
                    await onEvent(.completed(result))
                } catch {
                    if Task.isCancelled || error is CancellationError {
                        throw CancellationError()
                    }
                    let message = error.localizedDescription
                    let result = ProbeResult(
                        round: round,
                        probe: prepared,
                        response: nil,
                        evaluation: Evaluation(status: .error, notes: [message]),
                        errorMessage: message
                    )
                    results.append(result)
                    await onEvent(.completed(result))
                }
            }
        }
        return results
    }
}

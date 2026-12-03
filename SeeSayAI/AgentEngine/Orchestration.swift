// SEESAY_RESUMABLE_STREAM_V04
import Foundation

public protocol Reviewing: Sendable {
    func evaluate(plan: TaskPlan, outcomes: [StepOutcome]) -> (accepted: Bool, concerns: [String])
}
public struct DefaultReviewer: Reviewing {
    public init() {}
    public func evaluate(plan: TaskPlan, outcomes: [StepOutcome]) -> (accepted: Bool, concerns: [String]) {
        var concerns: [String] = []
        for s in plan.steps {
            guard let o = outcomes.first(where: { $0.id == s.id }) else { concerns.append("Missing result for \(s.id)"); continue }
            if o.status != .succeeded { concerns.append("\(s.id): \(o.status.rawValue)") }
            if o.status == .succeeded && o.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { concerns.append("Empty successful result: \(s.id)") }
        }
        // Semantic verification requires an explicit model-based or deterministic checker; do not claim it here.
        return (concerns.isEmpty, concerns)
    }
}
public protocol ProgressReporting: Sendable {
    func stepChanged(id: String, status: TaskStatus) async
    func stepFinished(_ outcome: StepOutcome) async
}
public extension ProgressReporting {
    func stepFinished(_ outcome: StepOutcome) async {}
}
public struct SilentProgress: ProgressReporting {
    public init() {}
    public func stepChanged(id: String, status: TaskStatus) async {}
}

public struct AgentOrchestrator: Sendable {
    public let registry: AgentRegistry
    public let maxParallel: Int
    public let timeoutSeconds: Double
    public let reporter: any ProgressReporting
    public init(registry: AgentRegistry, maxParallel: Int = 3, timeoutSeconds: Double = 45, reporter: any ProgressReporting = SilentProgress()) {
        self.registry = registry
        self.maxParallel = max(1, min(8, maxParallel))
        self.timeoutSeconds = max(1, timeoutSeconds)
        self.reporter = reporter
    }
    private func perform(_ step: PlanStep, input: AgentInput, upstream: [String: String]) async -> StepOutcome {
        let start = Date()
        await reporter.stepChanged(id: step.id, status: .running)
        let result: StepOutcome
        do {
            try Task.checkCancellation()
            let worker = try registry.worker(for: step.worker)
            let text = try await withThrowingTaskGroup(of: String.self) { group in
                group.addTask { try await worker.execute(WorkRequest(step: step, input: input, upstream: upstream)) }
                group.addTask {
                    try await Task.sleep(nanoseconds: UInt64(timeoutSeconds * 1_000_000_000))
                    throw AgentError.toolUnavailable("step timed out")
                }
                defer { group.cancelAll() }
                guard let first = try await group.next() else { throw AgentError.cancelled }
                return first
            }
            result = .init(id: step.id, worker: step.worker, status: .succeeded, text: text, elapsed: Date().timeIntervalSince(start))
        } catch is CancellationError {
            result = .init(id: step.id, worker: step.worker, status: .cancelled, text: "cancelled", elapsed: Date().timeIntervalSince(start))
        } catch {
            result = .init(id: step.id, worker: step.worker, status: .failed, text: error.localizedDescription, elapsed: Date().timeIntervalSince(start))
        }
        await reporter.stepFinished(result)
        await reporter.stepChanged(id: step.id, status: result.status)
        return result
    }
    public func execute(plan: TaskPlan, input: AgentInput, completed: [StepOutcome] = []) async throws -> [StepOutcome] {
        try plan.validate()
        // Only a validated, same-worker successful step is reusable. Failures are rerunnable.
        var outcomes: [String: StepOutcome] = [:]
        for saved in completed where saved.status == .succeeded {
            if let step = plan.steps.first(where: { $0.id == saved.id }), step.worker == saved.worker {
                outcomes[saved.id] = saved
            }
        }
        while outcomes.count < plan.steps.count {
            try Task.checkCancellation()
            let ready = plan.steps.filter { step in
                outcomes[step.id] == nil && step.dependencies.allSatisfy { outcomes[$0] != nil }
            }
            guard !ready.isEmpty else { throw AgentError.invalidPlan("Unresolvable dependencies") }
            let batch = Array(ready.prefix(maxParallel))
            await withTaskGroup(of: StepOutcome.self) { group in
                for step in batch {
                    let failedDependency = step.dependencies.contains { outcomes[$0]?.status != .succeeded }
                    if failedDependency {
                        group.addTask {
                            let output = StepOutcome(id: step.id, worker: step.worker, status: .skipped, text: "Dependency failed", elapsed: 0)
                            await reporter.stepFinished(output)
                            await reporter.stepChanged(id: step.id, status: .skipped)
                            return output
                        }
                    } else {
                        let upstream = Dictionary(uniqueKeysWithValues: step.dependencies.compactMap { id in outcomes[id].map { (id, $0.text) } })
                        group.addTask { await perform(step, input: input, upstream: upstream) }
                    }
                }
                for await outcome in group { outcomes[outcome.id] = outcome }
            }
        }
        return plan.steps.compactMap { outcomes[$0.id] }
    }
}

/// UI decides when to issue the one-shot authorization token; it is consumed before *any* worker call.
public struct SeeSayAgentEngine: Sendable {
    private let router: any IntentRouting
    private let planner: any Planning
    private let orchestrator: AgentOrchestrator
    private let reviewer: any Reviewing
    private let authorization: AuthorizationGate
    public init(router: any IntentRouting = DefaultIntentRouter(), planner: any Planning = DefaultPlanner(), orchestrator: AgentOrchestrator, reviewer: any Reviewing = DefaultReviewer(), authorization: AuthorizationGate) {
        self.router = router; self.planner = planner; self.orchestrator = orchestrator
        self.reviewer = reviewer; self.authorization = authorization
    }
    public func run(input: AgentInput, approvalToken: UUID,
                    resumePlan: TaskPlan? = nil, completedOutcomes: [StepOutcome] = []) async throws -> RunResult {
        guard await authorization.consume(approvalToken) else { throw AgentError.noPermission }
        if let resumePlan {
            try resumePlan.validate()
            let outcomes = try await orchestrator.execute(plan: resumePlan, input: input, completed: completedOutcomes)
            let review = reviewer.evaluate(plan: resumePlan, outcomes: outcomes)
            let answer = outcomes.filter { $0.status == .succeeded }
                .map { "[\($0.worker.rawValue)] \($0.text)" }.joined(separator: "\n\n")
            return RunResult(route: .coordinated, plan: resumePlan, steps: outcomes,
                             answer: answer, accepted: review.accepted, concerns: review.concerns)
        }
        let route = router.route(input)
        if route == .fast {
            let kind: AgentKind
            let lower = input.request.lowercased()
            if lower.contains("翻译") || lower.contains("translate") { kind = .translation }
            else if lower.contains("报错") || lower.contains("代码") || lower.contains("code") { kind = .code }
            else if lower.contains("pdf") || lower.contains("文档") { kind = .document }
            else { kind = .context }
            let plan = TaskPlan(steps: [.init(id: "fast", worker: kind, instruction: input.request, acceptance: "Answer user request")])
            let outcomes = try await orchestrator.execute(plan: plan, input: input)
            let review = reviewer.evaluate(plan: plan, outcomes: outcomes)
            return RunResult(route: .fast, plan: plan, steps: outcomes, answer: outcomes.map(\.text).joined(separator: "\n"), accepted: review.accepted, concerns: review.concerns)
        }
        let plan = try await planner.createPlan(for: input)
        let outcomes = try await orchestrator.execute(plan: plan, input: input)
        let review = reviewer.evaluate(plan: plan, outcomes: outcomes)
        let answer = outcomes.filter { $0.status == .succeeded }.map { "[\($0.worker.rawValue)] \($0.text)" }.joined(separator: "\n\n")
        return RunResult(route: .coordinated, plan: plan, steps: outcomes, answer: answer, accepted: review.accepted, concerns: review.concerns)
    }
}

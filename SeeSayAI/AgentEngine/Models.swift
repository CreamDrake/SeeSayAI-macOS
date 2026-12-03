// SEESAY_RESUMABLE_STREAM_V04
import Foundation

public enum AgentKind: String, Codable, CaseIterable, Sendable {
    case context, code, document, research, translation, tool
}
public enum TaskStatus: String, Codable, Sendable {
    case pending, running, succeeded, failed, skipped, cancelled
}
public enum ExecutionRoute: String, Codable, Sendable { case fast, coordinated }

public struct AgentInput: Sendable {
    public let request: String
    public let context: String
    /// Attachment descriptors or extracted user-approved text, never raw private content logs.
    public let attachments: [String]
    public init(request: String, context: String = "", attachments: [String] = []) {
        self.request = request; self.context = context; self.attachments = attachments
    }
}
public struct PlanStep: Codable, Sendable, Equatable {
    public let id: String
    public let worker: AgentKind
    public let instruction: String
    public let dependencies: [String]
    public let acceptance: String
    public init(id: String, worker: AgentKind, instruction: String, dependencies: [String] = [], acceptance: String) {
        self.id = id; self.worker = worker; self.instruction = instruction
        self.dependencies = dependencies; self.acceptance = acceptance
    }
}
public struct TaskPlan: Codable, Sendable {
    public let steps: [PlanStep]
    public init(steps: [PlanStep]) { self.steps = steps }
    public func validate() throws {
        guard !steps.isEmpty, steps.count <= 24 else { throw AgentError.invalidPlan("Plan must have 1...24 steps") }
        let ids = steps.map(\.id)
        guard Set(ids).count == ids.count else { throw AgentError.invalidPlan("Duplicate step id") }
        let known = Set(ids)
        for s in steps {
            guard !s.id.isEmpty, !s.instruction.isEmpty, !s.acceptance.isEmpty else { throw AgentError.invalidPlan("Empty step fields") }
            guard s.dependencies.allSatisfy({ known.contains($0) && $0 != s.id }) else { throw AgentError.invalidPlan("Unknown/self dependency") }
        }
        var resolved = Set<String>()
        while resolved.count < steps.count {
            let ready = steps.filter { !resolved.contains($0.id) && Set($0.dependencies).isSubset(of: resolved) }
            guard !ready.isEmpty else { throw AgentError.invalidPlan("Cycle detected") }
            ready.forEach { resolved.insert($0.id) }
        }
    }
}
public struct StepOutcome: Codable, Sendable {
    public let id: String
    public let worker: AgentKind
    public let status: TaskStatus
    public let text: String
    public let elapsed: TimeInterval
    public nonisolated init(id: String, worker: AgentKind, status: TaskStatus, text: String, elapsed: TimeInterval) {
        self.id = id; self.worker = worker; self.status = status; self.text = text; self.elapsed = elapsed
    }
}
public struct RunResult: Sendable {
    public let route: ExecutionRoute
    public let plan: TaskPlan?
    public let steps: [StepOutcome]
    public let answer: String
    public let accepted: Bool
    public let concerns: [String]
}
public enum AgentError: Error, LocalizedError, Sendable {
    case invalidPlan(String), noWorker(AgentKind), noPermission, toolUnavailable(String), providerUnavailable, cancelled
    public var errorDescription: String? {
        switch self {
        case .invalidPlan(let e): return e
        case .noWorker(let k): return "No worker for \(k.rawValue)"
        case .noPermission: return "Explicit user authorization is required before remote submission"
        case .toolUnavailable(let t): return "Tool unavailable: \(t)"
        case .providerUnavailable: return "Model transport is not configured"
        case .cancelled: return "Cancelled"
        }
    }
}
/// A one-shot object created only after the UI explicitly presents the payload scope and receives approval.
public actor AuthorizationGate {
    private var permitted: Set<UUID> = []
    public init() {}
    public func issueAfterExplicitApproval() -> UUID { let id = UUID(); permitted.insert(id); return id }
    public func consume(_ id: UUID) -> Bool { permitted.remove(id) != nil }
}

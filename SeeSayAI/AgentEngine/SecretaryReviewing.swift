import Foundation

/// Deterministic completeness & policy checks, NOT a factual truth verifier.
/// No extra API requests, so the four-call budget remains unchanged.
public struct SecretaryReviewer: Reviewing {
    public init() {}
    public func evaluate(plan: TaskPlan, outcomes: [StepOutcome]) -> (accepted: Bool, concerns: [String]) {
        var issues: [String] = []
        let map = Dictionary(outcomes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        if map.count != outcomes.count { issues.append("Duplicate step outcomes") }
        for step in plan.steps {
            guard let outcome = map[step.id] else { issues.append("Missing: \(step.id)"); continue }
            if outcome.worker != step.worker { issues.append("Worker mismatch: \(step.id)") }
            guard outcome.status == .succeeded else { issues.append("\(step.id): \(outcome.status.rawValue)"); continue }
            let answer = outcome.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if answer.isEmpty { issues.append("Empty response: \(step.id)") }
        }
        if outcomes.count != plan.steps.count { issues.append("Unexpected number of step outcomes") }
        return (issues.isEmpty, issues)
    }
}

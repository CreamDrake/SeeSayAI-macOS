import Foundation

/// Per-run guard for *attempted* model calls. A reservation is never refunded:
/// cancellation or transport failure may happen after a request reaches a provider.
public actor ModelCallBudget {
    public let limit: Int
    private var reserved = 0

    public init(limit: Int) {
        self.limit = max(0, limit)
    }

    public func reserve() throws {
        guard reserved < limit else { throw ModelCallBudgetError.exceeded(limit: limit) }
        reserved += 1
    }

    public func snapshot() -> (reserved: Int, limit: Int) {
        (reserved, limit)
    }
}

public enum ModelCallBudgetError: Error, LocalizedError, Sendable {
    case exceeded(limit: Int)

    public var errorDescription: String? {
        switch self {
        case .exceeded(let limit):
            return "Agent model call budget exhausted (limit: \(limit))"
        }
    }
}

/// All model-backed Workers in one run share this wrapper. The actor makes
/// reservations atomic even if three workers arrive at the same instant.
public struct BudgetedAgentModel: ModelGenerating {
    private let upstream: any ModelGenerating
    private let budget: ModelCallBudget

    public init(upstream: any ModelGenerating, budget: ModelCallBudget) {
        self.upstream = upstream
        self.budget = budget
    }

    public func respond(system: String, user: String) async throws -> String {
        try Task.checkCancellation()
        try await budget.reserve()
        try Task.checkCancellation()
        return try await upstream.respond(system: system, user: user)
    }
}

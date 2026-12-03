import Foundation

/// Permission for actual side effects is separate from the user's selection to use a cloud model.
public enum SecretaryActionRisk: String, Codable, Sendable { case readOnly, write, destructive, externalTransmission }
public struct SecretaryActionRequest: Sendable {
    public let id: UUID
    public let risk: SecretaryActionRisk
    public let action: String
    public let resource: String
    public init(id: UUID = UUID(), risk: SecretaryActionRisk, action: String, resource: String) {
        self.id = id; self.risk = risk; self.action = action; self.resource = resource
    }
}
public struct SecretaryActionReceipt: Sendable {
    public let requestID: UUID
    public let performed: Bool
    public let details: String
}
/// A request-bound, single-use approval gate. No default blanket shell access.
public actor SecretaryActionGate {
    private var permitted: Set<UUID> = []
    public init() {}
    public func approveSpecificRequest(_ request: SecretaryActionRequest) {
        permitted.insert(request.id)
    }
    public func authorize(_ request: SecretaryActionRequest) throws {
        guard permitted.remove(request.id) != nil else { throw AgentError.noPermission }
    }
}
public struct SecretaryDisabledActionBridge: Sendable {
    public init() {}
    public func execute(_ request: SecretaryActionRequest, gate: SecretaryActionGate) async throws -> SecretaryActionReceipt {
        try await gate.authorize(request)
        throw AgentError.toolUnavailable("No local write/delete/external action adapter installed")
    }
}

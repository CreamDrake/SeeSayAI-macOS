import Foundation

/// Source records only; citations are not verified unless an adapter supplies content hashes.
public struct SecretaryEvidence: Codable, Sendable, Equatable {
    public enum Origin: String, Codable, Sendable { case screenshot, attachment, userSelection, conversation, web }
    public let id: UUID
    public let origin: Origin
    public let label: String
    public let locator: String?
    public let coverage: String?
    public init(id: UUID = UUID(), origin: Origin, label: String, locator: String? = nil, coverage: String? = nil) {
        self.id = id; self.origin = origin; self.label = label; self.locator = locator; self.coverage = coverage
    }
}
public struct SecretaryStructuredResult: Sendable {
    public let summary: String
    public let evidence: [SecretaryEvidence]
    public let limitations: [String]
    public let nextActions: [String]
    public let executionSucceeded: Bool
    public init(summary: String, evidence: [SecretaryEvidence] = [], limitations: [String] = [],
                nextActions: [String] = [], executionSucceeded: Bool = false) {
        self.summary = summary; self.evidence = evidence; self.limitations = limitations
        self.nextActions = nextActions; self.executionSucceeded = executionSucceeded
    }
}
public enum SecretaryResultComposer {
    public static func compose(_ result: RunResult, evidence: [SecretaryEvidence] = []) -> SecretaryStructuredResult {
        let succeeded = result.steps.filter { $0.status == .succeeded }
        var limits = result.concerns
        if result.plan?.steps.contains(where: { $0.worker == .research }) == true {
            limits.append("Research requires a connected source provider; unverified links cannot be cited as researched")
        }
        if result.plan?.steps.contains(where: { $0.worker == .tool }) == true {
            limits.append("No file or system changes are claimed without an action receipt")
        }
        if evidence.isEmpty { limits.append("No machine-verifiable source records attached") }
        return SecretaryStructuredResult(summary: result.answer, evidence: evidence, limitations: limits,
            nextActions: result.accepted ? [] : ["Review incomplete or failed steps"],
            executionSucceeded: result.accepted && succeeded.count == result.plan?.steps.count)
    }
}

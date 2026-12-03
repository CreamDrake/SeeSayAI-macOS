import Foundation

/// Metrics are in memory only. Never record prompt, raw attachments, credentials or outputs.
public struct SecretaryRunMetrics: Sendable {
    public let elapsedSeconds: Double
    public let succeeded: Int
    public let failed: Int
    public let skipped: Int
    public let cancelled: Int
    public let accepted: Bool
    public init(result: RunResult, elapsedSeconds: Double) {
        self.elapsedSeconds = elapsedSeconds
        succeeded = result.steps.filter { $0.status == .succeeded }.count
        failed = result.steps.filter { $0.status == .failed }.count
        skipped = result.steps.filter { $0.status == .skipped }.count
        cancelled = result.steps.filter { $0.status == .cancelled }.count
        accepted = result.accepted
    }
}
public actor SecretaryRunMetricsBuffer {
    private var values: [SecretaryRunMetrics] = []
    public init() {}
    public func record(_ value: SecretaryRunMetrics) { values.append(value) }
    public func snapshot() -> [SecretaryRunMetrics] { values }
    public func reset() { values.removeAll() }
}

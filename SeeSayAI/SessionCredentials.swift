import Foundation

/// Deliberately has no persistence, logging, Codable, or keychain capability.
@MainActor final class SessionCredentials {
    private var values: [String: String] = [:]
    func read(account: String) -> String? { values[account] }
    func set(_ key: String, account: String) { values[account] = key }
    func remove(account: String) { values.removeValue(forKey: account) }
    func clear() { values.removeAll(keepingCapacity: false) }
}

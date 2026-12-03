import Foundation
import Observation

extension Notification.Name { static let seeSayCredentialsCleared = Notification.Name("SeeSayAI.CredentialsCleared") }

@Observable @MainActor final class AISettings {
    static let shared = AISettings()
    private(set) var configuration: AIConfiguration
    private(set) var credentialRevision = 0
    private(set) var cleanupError: String?
    private let credentials = SessionCredentials()
    private let defaultsKey = "SeeSayAI.Qwen.Configuration.v1"
    private init() {
        configuration = UserDefaults.standard.data(forKey: defaultsKey)
            .flatMap { try? JSONDecoder().decode(AIConfiguration.self, from: $0) } ?? AIConfiguration()
        // Only the non-secret connection preferences survive a launch.
        if CommandLine.arguments.contains("--offline-demo-testing") { configuration = AIConfiguration() }
        else { cleanupError = LegacyCredentialCleanup.removeSavedKeys() }
    }
    func credential(for config: AIConfiguration) throws -> String {
        guard let key = credentials.read(account: config.credentialAccount), !key.isEmpty else { throw AIError.credential }
        return key
    }
    func hasCredential(for config: AIConfiguration) -> Bool { credentials.read(account: config.credentialAccount) != nil }
    func save(_ value: AIConfiguration, newKey: String) throws {
        var config = value
        config.model = config.model.trimmingCharacters(in: .whitespacesAndNewlines)
        _ = try config.endpoint()
        let key = newKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if let cleanupError, !key.isEmpty || config.enabled { throw AIError.configuration(cleanupError) }
        if !key.isEmpty {
            guard !key.contains(where: { $0.isWhitespace || $0.isNewline }) else { throw AIError.configuration("API Key 中不能包含空格或换行。") }
            credentials.set(key, account: config.credentialAccount)
            credentialRevision += 1
        }
        if config.enabled { _ = try credential(for: config) }
        UserDefaults.standard.set(try JSONEncoder().encode(config), forKey: defaultsKey)
        configuration = config
    }
    func removeKey(for config: AIConfiguration) throws {
        credentials.remove(account: config.credentialAccount); credentialRevision += 1
        NotificationCenter.default.post(name: .seeSayCredentialsCleared, object: config.credentialAccount)
    }
    func clearSession() {
        credentials.clear(); credentialRevision += 1
        NotificationCenter.default.post(name: .seeSayCredentialsCleared, object: nil)
    }
    func cleanupLegacyKeys() { cleanupError = LegacyCredentialCleanup.removeSavedKeys() }
}

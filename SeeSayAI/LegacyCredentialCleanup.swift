import Foundation
import Security

/// Delete only entries created by SeeSayAI 12. Never reads or creates a secret.
@MainActor enum LegacyCredentialCleanup {
    static func removeSavedKeys() -> String? {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "com.seesay.ai.qwen.credentials"]
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            return "旧版钥匙串记录尚未清理（\(status)）。请允许 macOS 的本应用钥匙串操作后，点击重新清理。新版不会新增或读取钥匙串密钥。"
        }
        return nil
    }
}

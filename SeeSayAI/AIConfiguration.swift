import Foundation

nonisolated enum AIServiceProvider: String, CaseIterable, Identifiable, Sendable {
    case qwen, deepseek
    var id: String { rawValue }
    var title: String { self == .qwen ? "千问（百炼）" : "DeepSeek（官方）" }
    var shortName: String { self == .qwen ? "千问" : "DeepSeek" }
    var defaultBaseURL: String { self == .qwen ? "https://dashscope.aliyuncs.com/compatible-mode/v1" : "https://api.deepseek.com" }
    var defaultModel: String { self == .qwen ? "qwen3.7-plus" : "deepseek-flash" }
    var keyHelpURL: URL { URL(string: self == .qwen ? "https://help.aliyun.com/zh/model-studio/get-api-key" : "https://platform.deepseek.com/api_keys")! }
}

nonisolated struct AIConfiguration: Codable, Equatable, Sendable {
    var enabled = false
    var baseURL = "https://dashscope.aliyuncs.com/compatible-mode/v1"
    var model = "qwen3.7-plus"
    var thinking = false

    // Derived from the validated endpoint, so old saved preferences decode unchanged.
    nonisolated var provider: AIServiceProvider {
        URL(string: baseURL.trimmingCharacters(in: .whitespacesAndNewlines))?.host?.lowercased() == "api.deepseek.com" ? .deepseek : .qwen
    }

    nonisolated func endpoint() throws -> URL {
        let raw = baseURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: raw), let host = url.host?.lowercased(), url.scheme == "https",
              url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
              url.port == nil || url.port == 443, !host.contains("{") else {
            throw AIError.configuration("请填写百炼或 DeepSeek 官方的 HTTPS Base URL，不含用户名、查询参数或片段。")
        }
        let isQwen = (["dashscope.aliyuncs.com", "dashscope-intl.aliyuncs.com", "dashscope-us.aliyuncs.com"].contains(host) || host.hasSuffix(".maas.aliyuncs.com")) && ["/compatible-mode/v1", "/compatible-mode/v1/chat/completions"].contains(url.path)
        let isDeepSeek = host == "api.deepseek.com" && ["", "/v1", "/chat/completions", "/v1/chat/completions"].contains(url.path)
        guard isQwen || isDeepSeek else {
            throw AIError.configuration("仅支持百炼兼容接口或 DeepSeek 官方接口 https://api.deepseek.com。请检查服务地址与路径。")
        }
        let model = model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !model.isEmpty, model.count <= 120, !model.contains(where: { $0.isWhitespace || $0.isNewline }) else {
            throw AIError.configuration("请填写当前服务有效的模型 ID。")
        }
        return url.path.hasSuffix("/chat/completions") ? url : url.appendingPathComponent("chat/completions")
    }
    nonisolated var credentialAccount: String { (try? endpoint().absoluteString) ?? baseURL }
}

nonisolated enum AIError: LocalizedError {
    case configuration(String), credential, network, http(Int), service(Int, String), invalidResponse, interrupted, context(String)
    var errorDescription: String? {
        switch self {
        case .configuration(let message), .context(let message): return message
        case .credential: return "本次运行尚未提供当前节点的 API Key。请打开 AI 设置填写并点击「本次使用」；密钥不会保存。"
        case .network: return "网络连接未完成。请检查网络与模型服务节点后重试；问题和附件仍保留。"
        case .http(let status):
            switch status {
            case 401: return "模型服务未接受 API Key（401）。请确认密钥有效且与所选服务和地域一致。"
            case 403: return "模型服务拒绝访问（403）。请检查账号与模型授权。"
            case 404: return "模型或接口不存在（404）。请检查 Base URL 和模型 ID。"
            case 408, 504: return "模型请求超时，请稍后重试。"
            case 413: return "本次资料超过服务大小限制，请减少附件后重新发送。"
            case 429: return "模型服务返回额度或频率限制（429）。请在对应服务控制台检查后重试。"
            case 400, 422: return "模型服务未接受请求（HTTP \(status)）。服务端未提供可读取的详细原因；请检查模型、节点与请求参数。"
            default: return "模型请求未完成（HTTP \(status)），请稍后重试。"
            }
        case .service(let status, let detail):
            return "模型请求失败（HTTP \(status)）。\n\(detail)"
        case .invalidResponse: return "未收到可显示的模型回答，请检查模型配置后重试。"
        case .interrupted: return "连接在回答完成前中断，已保留收到的部分。可点击重试。"
        }
    }
}

/// Decode only bounded JSON errors. Details stay in memory and never include the supplied credential.
nonisolated enum QwenServiceError {
    static func make(status: Int, data: Data, key: String, requestID: String? = nil) -> AIError {
        guard data.count <= 32_768,
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return .http(status) }
        let error = object["error"] as? [String: Any] ?? object
        func clean(_ raw: String, limit: Int) -> String {
            var value = raw
            if !key.isEmpty { value = value.replacingOccurrences(of: key, with: "[密钥已隐藏]") }
            for pattern in [#"(?i)Bearer\s+[^\s\"',;]+"#, #"(?i)sk-[A-Za-z0-9_-]+"#, #"(?i)data:[^\s,]+;base64,[A-Za-z0-9+/=]+"#] {
                value = value.replacingOccurrences(of: pattern, with: "[已隐藏]", options: .regularExpression)
            }
            value = value.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
            value = String(value.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) })
            return String(value.prefix(limit))
        }
        var lines: [String] = []
        if let raw = error["code"] as? String ?? error["type"] as? String {
            let value = clean(raw, limit: 120)
            if !value.isEmpty { lines.append("错误码：" + value) }
        }
        if let raw = error["message"] as? String {
            let value = clean(raw, limit: 600)
            if !value.isEmpty { lines.append("服务端说明：" + value) }
        }
        if let raw = object["request_id"] as? String ?? error["request_id"] as? String ?? requestID {
            let value = clean(raw, limit: 120)
            if !value.isEmpty { lines.append("请求编号：" + value) }
        }
        return lines.isEmpty ? .http(status) : .service(status, lines.joined(separator: "\n"))
    }
}

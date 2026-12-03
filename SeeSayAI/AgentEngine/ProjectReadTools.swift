// SEESAY_TOOL_PROGRESS_V055
import Foundation

// SEESAY_TOOL_LOOP_V05: no filesystem writes, process execution or unrestricted paths.
// Every path is relative to the single user-approved SeeSay-AI project root.
nonisolated enum ProjectReadTools {
    nonisolated enum ToolFault: LocalizedError {
        case invalid(String)
        var errorDescription: String? {
            if case .invalid(let message) = self { return message }
            return "工具参数不合法"
        }
    }

    private static let blockedComponents: Set<String> = [
        ".git", ".svn", ".hg", ".build", "build", "builds", "backups", "agentruntimebackups",
        "deriveddata", "__pycache__", "node_modules", "verification_reports", "xcuserdata",
        "private", "secrets", ".ssh", ".aws", "credentials", "keychain"
    ]
    private static let allowedExtensions: Set<String> = [
        "swift", "md", "txt", "json", "py", "yaml", "yml", "toml", "plist",
        "html", "css", "js", "ts", "sh", "csv", "xml", "xcconfig"
    ]

    // SEESAY_TOOL_PROGRESS_V055: "Secretary" is an ordinary source-code symbol,
    // not a credential. Keep denying actual secrets such as secretKey.json.
    nonisolated private static func sensitiveComponent(_ name: String) -> Bool {
        let normalized = name.lowercased().replacingOccurrences(of: "secretary", with: "")
        return ["secret", "credential", "apikey", "api_key", "access_key", "token",
            "password", "private", "keychain"].contains { normalized.contains($0) }
    }

    nonisolated static func resolve(root: URL, relative: String) throws -> URL {
        let trimmed = relative.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("/"), !trimmed.hasPrefix("~"),
              !trimmed.contains("\\"), trimmed.utf8.count < 512 else {
            throw ToolFault.invalid("路径必须是项目内相对路径")
        }
        let parts = trimmed.split(separator: "/").map(String.init)
        guard parts.count < 20 && parts.allSatisfy({ part in
            part == "." || (part != ".." && !part.hasPrefix(".") &&
                !blockedComponents.contains(part.lowercased()) &&
                !sensitiveComponent(part) &&
                !part.lowercased().hasSuffix(".log"))
        }) else { throw ToolFault.invalid("此路径含有禁止访问的目录或文件名") }
        let canonicalRoot = root.resolvingSymlinksInPath().standardizedFileURL
        let candidate = parts.reduce(canonicalRoot) { $0.appendingPathComponent($1) }
            .resolvingSymlinksInPath().standardizedFileURL
        guard candidate.path == canonicalRoot.path || candidate.path.hasPrefix(canonicalRoot.path + "/") else {
            throw ToolFault.invalid("禁止通过符号链接或相对路径越过项目目录")
        }
        return candidate
    }

    nonisolated static func redactSensitiveLines(_ value: String) -> String {
        var output = value
        let patterns = [
            #"(?i)Bearer\s+[^\s\"']+"#,
            #"(?i)sk-[A-Za-z0-9_-]{12,}"#,
            #"(?i)(api[_-]?key|access[_-]?token|secret[_-]?key|password)\s*[:=]\s*[^,\n\r]+"#
        ]
        for pattern in patterns {
            output = output.replacingOccurrences(of: pattern, with: "[凭据已隐藏]", options: .regularExpression)
        }
        return output
    }

    nonisolated static func isReadableText(_ url: URL) -> Bool {
        let name = url.lastPathComponent.lowercased()
        if name.hasPrefix(".") || sensitiveComponent(name) || name.hasSuffix(".bak") { return false }
        return allowedExtensions.contains(url.pathExtension.lowercased())
    }

    nonisolated static func execute(name: String, argumentsJSON: String, root: URL) throws -> String {
        guard argumentsJSON.utf8.count < 8192,
              let data = argumentsJSON.data(using: .utf8),
              let args = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ToolFault.invalid("工具参数必须是有效 JSON 对象")
        }
        switch name {
        case "project_list":
            let relative = args["path"] as? String ?? "."
            let folder = try resolve(root: root, relative: relative)
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDirectory),
                  isDirectory.boolValue else { throw ToolFault.invalid("所选目录不存在") }
            let list = try FileManager.default.contentsOfDirectory(at: folder,
                includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey], options: [.skipsHiddenFiles])
            let filtered = list.filter { url in
                let p = url.lastPathComponent
                guard !blockedComponents.contains(p.lowercased()), !sensitiveComponent(p) else { return false }
                let flags = try? url.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey])
                if flags?.isSymbolicLink == true { return false }
                return flags?.isDirectory == true || isReadableText(url)
            }.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            let display = filtered.prefix(80).map { url in
                let directory = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
                return (directory ? "目录 " : "文件 ") + url.lastPathComponent
            }
            return "项目相对目录: \(relative)\n" + display.joined(separator: "\n") +
                (filtered.count > 80 ? "\n（还有更多条目，已截断）" : "")
        case "project_read":
            guard let relative = args["path"] as? String else { throw ToolFault.invalid("缺少 path") }
            let url = try resolve(root: root, relative: relative)
            guard isReadableText(url) else { throw ToolFault.invalid("此文件类型不允许读取") }
            let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
            guard attrs[.type] as? FileAttributeType == .typeRegular,
                  (attrs[.size] as? NSNumber)?.intValue ?? 999_999 <= 128_000 else {
                throw ToolFault.invalid("文件不存在、不是常规文件或超过 128 KB")
            }
            let data = try Data(contentsOf: url, options: .mappedIfSafe)
            guard let value = String(data: data, encoding: .utf8) else {
                throw ToolFault.invalid("文件不是 UTF-8 文本")
            }
            return "文件: \(relative)\n" + redactSensitiveLines(String(value.prefix(16_000))) +
                (value.count > 16_000 ? "\n（已截断，请缩小文件范围）" : "")
        case "project_search":
            guard let query = args["query"] as? String, (2...80).contains(query.count),
                  !query.contains("\n") else { throw ToolFault.invalid("query 需要 2–80 个字符") }
            let relative = args["path"] as? String ?? "."
            let folder = try resolve(root: root, relative: relative)
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDirectory), isDirectory.boolValue else {
                throw ToolFault.invalid("搜索目录不存在")
            }
            guard let enumerator = FileManager.default.enumerator(at: folder,
                    includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey],
                    options: [.skipsHiddenFiles, .skipsPackageDescendants]) else {
                throw ToolFault.invalid("无法枚举搜索目录")
            }
            let base = root.resolvingSymlinksInPath().standardizedFileURL
            var files = 0, hits = [String]()
            while let url = enumerator.nextObject() as? URL, files < 150, hits.count < 12 {
                let flags = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey])
                if flags?.isSymbolicLink == true { enumerator.skipDescendants(); continue }
                if flags?.isDirectory == true {
                    if blockedComponents.contains(url.lastPathComponent.lowercased()) ||
                        sensitiveComponent(url.lastPathComponent) { enumerator.skipDescendants() }
                    continue
                }
                guard isReadableText(url), (flags?.fileSize ?? 999_999) < 64_000 else { continue }
                files += 1
                guard let content = try? String(contentsOf: url, encoding: .utf8) else { continue }
                let lines = content.components(separatedBy: .newlines)
                for (i, line) in lines.enumerated() where hits.count < 12 {
                    if line.localizedCaseInsensitiveContains(query) {
                        hits.append(String(url.path.dropFirst(base.path.count + 1)) +
                                    ":\(i + 1) " + redactSensitiveLines(String(line.prefix(240))))
                    }
                }
            }
            return "检索 \"\(query)\"，扫描文本文件不超过 150 个；\n" +
                (hits.isEmpty ? "未找到匹配内容" : hits.joined(separator: "\n"))
        case "local_time":
            return ISO8601DateFormatter().string(from: Date())
        default:
            throw ToolFault.invalid("工具未在允许列表中")
        }
    }
}

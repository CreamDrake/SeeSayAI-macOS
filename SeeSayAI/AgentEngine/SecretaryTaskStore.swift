import Foundation

/// User-curated tasks. Writing requires an explicit call from a user-initiated action.
/// This API is not connected to the existing UI; automatic capture is prohibited.
public struct SecretarySavedTask: Codable, Sendable, Identifiable, Equatable {
    public enum State: String, Codable, Sendable { case open, inProgress, done, cancelled }
    public var id: UUID
    public var title: String
    public var details: String
    public var state: State
    public var dueAt: Date?
    public var updatedAt: Date
    public init(id: UUID = UUID(), title: String, details: String = "", state: State = .open,
                dueAt: Date? = nil, updatedAt: Date = Date()) {
        self.id = id; self.title = title; self.details = details; self.state = state
        self.dueAt = dueAt; self.updatedAt = updatedAt
    }
}
public enum SecretaryStoreError: Error { case invalidTitle, missingTask, invalidPath }
public actor SecretaryTaskStore {
    private let file: URL
    private var tasks: [UUID: SecretarySavedTask] = [:]
    public init(file: URL) throws {
        guard file.isFileURL else { throw SecretaryStoreError.invalidPath }
        self.file = file
        if FileManager.default.fileExists(atPath: file.path) {
            let data = try Data(contentsOf: file)
            let records = try JSONDecoder().decode([SecretarySavedTask].self, from: data)
            tasks = Dictionary(records.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        }
    }
    public func list() -> [SecretarySavedTask] {
        tasks.values.sorted { $0.updatedAt > $1.updatedAt }
    }
    @discardableResult public func saveUserApproved(_ task: SecretarySavedTask) throws -> UUID {
        guard !task.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              task.title.count <= 300, task.details.count <= 12000 else { throw SecretaryStoreError.invalidTitle }
        tasks[task.id] = task
        try persist()
        return task.id
    }
    public func setStateUserApproved(_ id: UUID, state: SecretarySavedTask.State) throws {
        guard var task = tasks[id] else { throw SecretaryStoreError.missingTask }
        task.state = state; task.updatedAt = Date(); tasks[id] = task; try persist()
    }
    public func deleteUserApproved(_ id: UUID) throws {
        tasks.removeValue(forKey: id); try persist()
    }
    public func eraseAllUserApproved() throws {
        tasks.removeAll(); try persist()
    }
    private func persist() throws {
        let fm = FileManager.default
        try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true,
                               attributes: [.posixPermissions: 0o700])
        let data = try JSONEncoder().encode(tasks.values.sorted { $0.updatedAt > $1.updatedAt })
        try data.write(to: file, options: .atomic)
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }
}

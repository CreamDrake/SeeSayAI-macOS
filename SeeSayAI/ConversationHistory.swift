// SEESAY_RESUMABLE_STREAM_V04
// SEESAY_PERFORMANCE_LOCAL_SELECTION_03
import Foundation
import Observation

nonisolated struct ArchivedTurn: Codable, Identifiable {
    let id: UUID
    let question: String
    let attachmentNames: [String]
    let answer: String
    let source: String
    let isPreset: Bool
    let failed: Bool
    let askedAt: Date? // nil for legacy sessions.
    let agentPlan: TaskPlan? // nil for plain model messages or older sessions.
    let agentOutcomes: [StepOutcome]? // completed Worker outputs only.
}
nonisolated struct ArchivedConversation: Codable, Identifiable {
    let id: UUID
    var updatedAt: Date
    var turns: [ArchivedTurn]
    var title: String { String(turns.first?.question.prefix(48) ?? "对话记录") }
}

/// Text-only local history. Attachments, file URLs, API keys and upload payloads are never archived.
@Observable @MainActor final class ConversationHistory {
    static let shared=ConversationHistory()
    private(set) var conversations: [ArchivedConversation]=[]
    private(set) var error: String?
    private let fileURL: URL
    init(directory: URL? = nil) {
        let base=directory ?? FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("SeeSayAI",isDirectory:true)
        fileURL=base.appendingPathComponent("conversations-v1.json")
        if let size=try? fileURL.resourceValues(forKeys:[.fileSizeKey]).fileSize,size<=12*1024*1024,
           let data=try? Data(contentsOf:fileURL),let entries=try? JSONDecoder().decode([ArchivedConversation].self,from:data) {
            conversations=Array(entries.prefix(50))
        }
    }
    func save(id: UUID, turns: [ConversationTurn], activeTurnID: UUID? = nil,
              agentPlan: TaskPlan? = nil, agentOutcomes: [StepOutcome] = []) {
        let values=turns.compactMap { turn -> ArchivedTurn? in
            let active = turn.id == activeTurnID
            guard let reply=turn.reply ?? (active ? DemoReply(body:"",source:"尚未收到模型输出",isPreset:false) : nil) else { return nil }
            return ArchivedTurn(id:turn.id,question:String(turn.question.prefix(12000)),attachmentNames:turn.attachmentNames,
                                answer:String(reply.body.prefix(60000)),source:reply.source,isPreset:reply.isPreset,
                                failed:turn.failed || active,askedAt:turn.askedAt,
                                agentPlan:active || turn.id == turns.last?.id ? agentPlan : nil,
                                agentOutcomes:active || turn.id == turns.last?.id ? agentOutcomes.filter { $0.status == .succeeded } : [])
        }
        guard !values.isEmpty else { return }
        let entry=ArchivedConversation(id:id,updatedAt:Date(),turns:values)
        conversations.removeAll { $0.id==id };conversations.insert(entry,at:0)
        conversations=Array(conversations.prefix(50));persist()
    }
    func remove(_ id: UUID) { conversations.removeAll { $0.id==id };persist() }
    func clear() { conversations=[];persist() }
    private func persist() {
        do {
            try FileManager.default.createDirectory(at:fileURL.deletingLastPathComponent(),withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
            var data=try JSONEncoder().encode(conversations)
            while data.count>10*1024*1024 && conversations.count>1 { conversations.removeLast();data=try JSONEncoder().encode(conversations) }
            while data.count>10*1024*1024 && conversations.count==1 && conversations[0].turns.count>1 {
                conversations[0].turns.removeFirst();data=try JSONEncoder().encode(conversations)
            }
            try data.write(to:fileURL,options:.atomic)
            try FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:fileURL.path)
            var url=fileURL;var values=URLResourceValues();values.isExcludedFromBackup=true;try? url.setResourceValues(values)
            error=nil
        } catch { self.error="历史记录暂未写入本机，当前对话仍保留。" }
    }
}

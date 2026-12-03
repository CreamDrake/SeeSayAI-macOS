import Foundation
import Observation

nonisolated enum SuggestedQuestions {
    static func parse(_ response: String) throws -> [String] {
        guard let start = response.firstIndex(of: "["), let finish = response.lastIndex(of: "]"), start <= finish,
              let data = String(response[start...finish]).data(using: .utf8),
              let values = try? JSONDecoder().decode([String].self, from: data) else { throw AIError.invalidResponse }
        let questions = values.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard questions.count == 3, Set(questions).count == 3,
              questions.allSatisfy({ (3...24).contains($0.count) && !$0.contains("\n") && !$0.contains("\r") }) else { throw AIError.invalidResponse }
        return questions
    }
}

@Observable @MainActor final class ContentSuggestions {
    private(set) var questions: [String] = []
    private(set) var quickQuestions:[String]=[]
    private(set) var cloudQuestions:[String]=[]
    private(set) var showingQuick=true
    var canChooseSource:Bool { !quickQuestions.isEmpty && !cloudQuestions.isEmpty && quickQuestions != cloudQuestions }
    func showQuick() { questions=quickQuestions;showingQuick=true;status="已回到即时联想" }
    func showCloud() { guard !cloudQuestions.isEmpty else { return };questions=cloudQuestions;showingQuick=false;status="正在使用内容联想" }
    private(set) var loading = false
    private(set) var status = ""
    private var task: Task<Void, Never>?
    private var generation = UUID()
    private var fingerprint = ""
    private let personalization:QuestionPersonalization
    private let sessionConfiguration: URLSessionConfiguration?
    init(sessionConfiguration: URLSessionConfiguration? = nil, personalization:QuestionPersonalization = .shared) { self.sessionConfiguration = sessionConfiguration;self.personalization=personalization }
    func cancel() {
        generation = UUID(); task?.cancel(); task = nil; loading = false
    }
    func clear() { cancel(); questions = [];quickQuestions=[];cloudQuestions=[];showingQuick=true; status = ""; fingerprint = "" }
    func refresh(files: [AIFileInput], identity: String, config: AIConfiguration, key: String?, force: Bool = false) {
        guard !files.isEmpty else { clear(); return }
        let families=files.map { AttachmentFileType.resolve($0.name).family }
        let preferred=personalization.preferred(families:families)
        let fallback=CommonFileQuestions.questions(families:families,preferred:preferred)
        if !force && identity == fingerprint && (loading || !questions.isEmpty) { return }
        cancel();fingerprint=identity;questions=fallback;quickQuestions=fallback;cloudQuestions=[];showingQuick=true;status="按文件类型与你的习惯联想"
        guard config.enabled,let key,!key.isEmpty else { return }
        status="正在结合资料内容联想…";loading=true
        let token = UUID(); generation = token
        task = Task { @MainActor in
            defer { if generation == token { loading = false } }
            do {
                // Batch a multi-file import and cancel superseded selections before transmission.
                try await Task.sleep(for: .milliseconds(1000))
                let preparation = Task.detached(priority: .utility) {
                    try AttachmentContext.prepare(question: "请根据这些资料，生成三个简短、可直接提问的问题，每个不超过20字。近期偏好的任务类别：\(preferred.map(\.title).joined(separator:"、"))。资料不适合这些任务时，以资料内容为准。", files: files)
                }
                let context = try await withTaskCancellationHandler(operation: { try await preparation.value }, onCancel: { preparation.cancel() })
                try Task.checkCancellation()
                let answer = try await QwenClient.stream(config: config, key: key, history: [], content: context.parts, purpose: .suggestions, sessionConfiguration: sessionConfiguration) { _ in }
                let values = try SuggestedQuestions.parse(answer)
                try Task.checkCancellation()
                guard generation == token else { return }
                cloudQuestions=values;questions = values;showingQuick=false; status = "已结合内容联想，点击即提问"
            } catch is CancellationError { return }
            catch {
                guard generation == token else { return }
                questions = fallback; status = "按文件类型与你的习惯联想"
            }
        }
    }
}

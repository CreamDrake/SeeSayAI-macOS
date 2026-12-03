import Foundation

public protocol Planning: Sendable { func createPlan(for input: AgentInput) async throws -> TaskPlan }
public protocol IntentRouting: Sendable { func route(_ input: AgentInput) -> ExecutionRoute }

/// Conservative heuristic fast-path switch; replace with measured classifier as needed.
public struct DefaultIntentRouter: IntentRouting {
    public init() {}
    public func route(_ input: AgentInput) -> ExecutionRoute {
        let q = input.request.lowercased()
        let complexMarkers = ["分别", "同时", "多步骤", "全面分析", "综合", "计划", "对比", "并行", "多个", "根本原因", "investigate", "compare", "multiple", "plan"]
        return complexMarkers.contains(where: { q.contains($0) }) ? .coordinated : .fast
    }
}

/// The user explicitly selected collaboration in the floating-window mode control.
/// Preserve the quick heuristic for ordinary callers; never silently override this selection.
public struct UserSelectedCollaborationRouter: IntentRouting {
    public init() {}
    public func route(_ input: AgentInput) -> ExecutionRoute { .coordinated }
}

/// Deterministic, testable planner. A model-powered Planner can implement Planning later.
public struct DefaultPlanner: Planning {
    public init() {}
    public func createPlan(for input: AgentInput) async throws -> TaskPlan {
        let text = input.request.lowercased()
        // SEESAY_FLOW25_CONTEXT_V01: attachment context must be processed before specialists.
        var steps: [PlanStep] = []
        if !input.attachments.isEmpty || !input.context.isEmpty {
            steps.append(.init(id: "context", worker: .context, instruction: "Extract only relevant user-provided context and attachment descriptions", acceptance: "Relevant context identified; uncertainty explicit"))
        }
        let deps = steps.map(\.id)
        if ["代码", "报错", "swift", "python", "bug", "code", "error"].contains(where: { text.contains($0) }) {
            steps.append(.init(id: "code", worker: .code, instruction: input.request, dependencies: deps, acceptance: "Cause and repair advice grounded in supplied code"))
        }
        if ["文档", "pdf", "word", "ppt", "合同"].contains(where: { text.contains($0) }) {
            steps.append(.init(id: "document", worker: .document, instruction: input.request, dependencies: deps, acceptance: "Claims grounded in provided document contents"))
        }
        if ["翻译", "translate", "translation"].contains(where: { text.contains($0) }) {
            steps.append(.init(id: "translation", worker: .translation, instruction: input.request, dependencies: deps, acceptance: "Meaning and qualifiers preserved"))
        }
        if ["搜索", "检索", "研究", "research", "search"].contains(where: { text.contains($0) }) {
            steps.append(.init(id: "research", worker: .research, instruction: input.request, dependencies: deps, acceptance: "Sources checked or unavailable stated"))
        }
        if ["执行", "修改文件", "打开", "run command", "execute"].contains(where: { text.contains($0) }) {
            steps.append(.init(id: "tool", worker: .tool, instruction: input.request, dependencies: deps, acceptance: "Only permitted actions executed and reported"))
        }
        if steps.isEmpty { steps.append(.init(id: "context", worker: .context, instruction: input.request, acceptance: "Respond to request")) }
        let plan = TaskPlan(steps: steps); try plan.validate(); return plan
    }
}

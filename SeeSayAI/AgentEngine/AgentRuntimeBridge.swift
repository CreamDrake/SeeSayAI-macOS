// SEESAY_RESUMABLE_STREAM_V04
import Foundation

/// A snapshot of the approved Qwen connection. Unlike ExistingQwenAgentModel,
/// this adapter does not re-read mutable settings between specialist calls.
/// Never persist or log `credential`.
struct ConsentScopedQwenAgentModel: ModelGenerating {
    let configuration: AIConfiguration
    let credential: String
    // SEESAY_FLOW25_CONTEXT_V01: only the dedicated context worker sees the raw multimodal payload.
    let preparedParts: [AIContentPart]

    func respond(system: String, user: String) async throws -> String {
        try Task.checkCancellation()
        let isContextWorker = system.hasPrefix("Extract relevant context only.")
        let taskText = AIContentPart.text("协同任务角色说明：\n" + system + "\n\n待处理任务：\n" + user)
        // Other workers only receive context worker conclusions, not full raw attachments.
        let content = isContextWorker ? [taskText] + preparedParts : [taskText]
        return try await QwenClient.stream(
            config: configuration,
            key: credential,
            history: [],
            content: content,
            purpose: .answer,
            onUpdate: { _ in }
        )
    }
}

/// Only call this after the existing ContentView one-time cloud confirmation.
/// The default planner is deterministic; it does not itself send an API request.
/// At most four model-backed specialists (context/code/document/translation)
/// can run once each. Research and Tool workers fail closed until wired.
private struct InterfaceAgentReporter: ProgressReporting {
    let update: @Sendable (String, TaskStatus) async -> Void
    let finish: @Sendable (StepOutcome) async -> Void
    func stepFinished(_ outcome: StepOutcome) async { await finish(outcome) }
    func stepChanged(id: String, status: TaskStatus) async { await update(id, status) }
}

enum ExperimentalAgentRuntime {
    static let maximumModelCalls = 4

    static func runApprovedText(prompt: String, configuration: AIConfiguration, credential: String,
                                preparedContext: PreparedAIContext? = nil, attachmentNames: [String] = [],
                                onProgress: @escaping @Sendable (String, TaskStatus) async -> Void = { _, _ in },
                                onOutcome: @escaping @Sendable (StepOutcome) async -> Void = { _ in },
                                resumePlan: TaskPlan? = nil, completedOutcomes: [StepOutcome] = []) async throws -> RunResult {
        try Task.checkCancellation()
        let gate = AuthorizationGate()
        let approved = await gate.issueAfterExplicitApproval()
        let model = ConsentScopedQwenAgentModel(configuration: configuration, credential: credential, preparedParts: preparedContext?.parts ?? [])
        // New budget for each user-initiated Agent run, shared by all model Workers.
        let budget = ModelCallBudget(limit: maximumModelCalls)
        let guardedModel = BudgetedAgentModel(upstream: model, budget: budget)
        let registry = AgentRegistry.standard(model: guardedModel)
        let executor = AgentOrchestrator(registry: registry, maxParallel: 3, timeoutSeconds: 120, reporter: InterfaceAgentReporter(update: onProgress, finish: onOutcome))
        let engine = SeeSayAgentEngine(router: UserSelectedCollaborationRouter(), planner: SecretaryPlanner(), orchestrator: executor, reviewer: SecretaryReviewer(), authorization: gate)
        return try await engine.run(input: AgentInput(request: prompt,
            context: preparedContext?.notes.joined(separator: "；") ?? "",
            attachments: attachmentNames), approvalToken: approved,
            resumePlan: resumePlan, completedOutcomes: completedOutcomes)
    }
}

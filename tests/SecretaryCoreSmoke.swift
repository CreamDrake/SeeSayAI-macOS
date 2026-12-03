import Foundation

struct FixedModel: ModelGenerating {
    func respond(system: String, user: String) async throws -> String {
        try Task.checkCancellation()
        return "synthetic: " + String(user.prefix(80))
    }
}

@main
struct SecretaryCoreSmoke {
    static func main() async throws {
        let planner = SecretaryPlanner()
        let p = try await planner.createPlan(for: AgentInput(request: "请结合 PDF 和 Swift 报错分析修复建议并翻译", attachments: ["a.pdf"]))
        try p.validate()
        precondition(p.steps.contains(where: { $0.id == "context" }))
        precondition(p.steps.filter { $0.worker == .code || $0.worker == .translation || $0.worker == .document || $0.worker == .context }.count <= 4)
        let budget = ModelCallBudget(limit: 4)
        let m = BudgetedAgentModel(upstream: FixedModel(), budget: budget)
        let executor = AgentOrchestrator(registry: AgentRegistry.standard(model: m), maxParallel: 3, timeoutSeconds: 3)
        let gate = AuthorizationGate()
        let token = await gate.issueAfterExplicitApproval()
        let engine = SeeSayAgentEngine(router: UserSelectedCollaborationRouter(), planner: SecretaryPlanner(), orchestrator: executor, reviewer: SecretaryReviewer(), authorization: gate)
        let result = try await engine.run(input: AgentInput(request: "代码报错并翻译", attachments: ["a.pdf"]), approvalToken: token)
        precondition(result.accepted)
        precondition(result.steps.count == 3)
        let snap = await budget.snapshot()
        precondition(snap.reserved == 3)
        var consumed = 0
        await withTaskGroup(of: Bool.self) { group in
            for _ in 0..<20 {
                group.addTask {
                    do { _ = try await m.respond(system: "test", user: "test"); return true }
                    catch { return false }
                }
            }
            for await ok in group { if ok { consumed += 1 } }
        }
        precondition(consumed == 1, "Only one of 20 requests may pass after 3 reservations")
        let action = SecretaryActionRequest(risk: .write, action: "edit", resource: "test.txt")
        let actionGate = SecretaryActionGate()
        do { try await actionGate.authorize(action); fatalError("Unexpected permission") } catch AgentError.noPermission { }
        await actionGate.approveSpecificRequest(action)
        try await actionGate.authorize(action)
        do { try await actionGate.authorize(action); fatalError("Reused token") } catch AgentError.noPermission { }

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("seesay-secretary-smoke-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = try SecretaryTaskStore(file: dir.appendingPathComponent("tasks.json"))
        let id = try await store.saveUserApproved(SecretarySavedTask(title: "Send meeting notes"))
        let list1 = await store.list()
        precondition(list1.count == 1)
        try await store.setStateUserApproved(id, state: .done)
        let list2 = await store.list()
        precondition(list2.first?.state == .done)
        let reopened = try SecretaryTaskStore(file: dir.appendingPathComponent("tasks.json"))
        let list3 = await reopened.list()
        precondition(list3.count == 1)
        try await reopened.deleteUserApproved(id)
        let list4 = await reopened.list()
        precondition(list4.isEmpty)
        print("Secretary core PASS: plan/DAG, three specialists, four-call atomic budget, one-shot action permission, opt-in task persistence")
    }
}

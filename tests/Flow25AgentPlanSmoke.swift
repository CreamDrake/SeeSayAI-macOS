import Foundation

@main struct Smoke {
 static func main() async throws {
   let planner = DefaultPlanner()
   let p1 = try await planner.createPlan(for: AgentInput(request: "分析 Swift 报错并解释 PDF 文档", attachments: ["error.png", "notes.pdf"]))
   try p1.validate()
   precondition(p1.steps.first?.worker == .context)
   precondition(p1.steps.first?.id == "context")
   precondition(p1.steps.contains { $0.worker == .code && $0.dependencies.contains("context") })
   precondition(p1.steps.contains { $0.worker == .document && $0.dependencies.contains("context") })
   let p2 = try await planner.createPlan(for: AgentInput(request: "翻译这张图", attachments: ["capture.png"]))
   precondition(p2.steps.first?.worker == .context)
   precondition(p2.steps.contains { $0.worker == .translation && $0.dependencies.contains("context") })
   let p3 = try await planner.createPlan(for: AgentInput(request: "请解释", attachments: ["capture.png"]))
   precondition(p3.steps.count == 1 && p3.steps[0].worker == .context)
   print("Flow25 planner smoke passed")
 }
}

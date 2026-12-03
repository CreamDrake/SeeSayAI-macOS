import Foundation

struct FakeModel: ModelGenerating {
    func respond(system: String, user: String) async throws -> String { "ok" }
}

@main
struct BudgetSmoke {
    static func main() async throws {
        let budget = ModelCallBudget(limit: 4)
        let model = BudgetedAgentModel(upstream: FakeModel(), budget: budget)
        let results = await withTaskGroup(of: Bool.self, returning: [Bool].self) { group in
            for _ in 0..<20 {
                group.addTask {
                    do { _ = try await model.respond(system: "test", user: "x"); return true }
                    catch { return false }
                }
            }
            var results: [Bool] = []
            for await result in group { results.append(result) }
            return results
        }
        precondition(results.filter { $0 }.count == 4, "Exactly four calls permitted")
        let state = await budget.snapshot()
        precondition(state.reserved == 4 && state.limit == 4)
        print("PASS: concurrent model call budget 4/20")
    }
}

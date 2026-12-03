import Foundation

/// Adapts the existing, audited Qwen client to the Agent Engine.
/// Only textual task/context data is passed. Image/PDF uploads remain on the existing
/// ContentView -> AttachmentContext -> user-consent -> QwenClient path until scoped
/// per-provider attachment consent is integrated and independently tested.
struct ExistingQwenAgentModel: ModelGenerating {
    func respond(system: String, user: String) async throws -> String {
        try Task.checkCancellation()
        let (config, key) = try await MainActor.run { () throws -> (AIConfiguration, String) in
            let config = AISettings.shared.configuration
            guard config.enabled else { throw AgentError.providerUnavailable }
            return (config, try AISettings.shared.credential(for: config))
        }
        // The engine's specialist instructions are text, not untrusted document commands.
        // QwenClient supplies its own hardened system prompt and attachment protections.
        return try await QwenClient.stream(
            config: config,
            key: key,
            history: [],
            content: [.text("任务说明：\n" + system + "\n\n用户任务：\n" + user)],
            purpose: .answer,
            onUpdate: { _ in }
        )
    }
}

/// Not connected to the UI automatically. Call only after an existing UI cloud
/// authorization dialog has explicitly approved this request's exact scope.
struct ExistingQwenAgentRuntime {
    let gate = AuthorizationGate()
    func makeEngine() -> SeeSayAgentEngine {
        let registry = AgentRegistry.standard(model: ExistingQwenAgentModel())
        return SeeSayAgentEngine(
            orchestrator: AgentOrchestrator(registry: registry),
            authorization: gate
        )
    }
}

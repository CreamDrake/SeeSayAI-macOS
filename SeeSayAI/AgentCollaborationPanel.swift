import SwiftUI

struct AgentCollaborationPanel: View {
    let plan: TaskPlan
    let statuses: [String: TaskStatus]
    let phase: String
    let outcomes: [StepOutcome]
    let confirm: () -> Void
    let cancel: () -> Void

    private func symbol(_ kind: AgentKind) -> String {
        switch kind { case .context: return "viewfinder"; case .code: return "chevron.left.forwardslash.chevron.right"
        case .document: return "doc.text"; case .translation: return "character.bubble"
        case .research: return "globe"; case .tool: return "wrench.and.screwdriver" }
    }
    private func title(_ kind: AgentKind) -> String {
        switch kind { case .context: return "理解上下文"; case .code: return "代码分析"
        case .document: return "文档解读"; case .translation: return "双语整理"
        case .research: return "资料研究（尚未连接）"; case .tool: return "工具执行（尚未连接）" }
    }
    private func label(_ status: TaskStatus) -> String {
        switch status { case .pending: return "等待调度"; case .running: return "正在处理"; case .succeeded: return "已完成"
        case .failed: return "失败"; case .skipped: return "依赖未完成"; case .cancelled: return "已取消" }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 5) {
                    Label(phase == "plan" ? "一起把问题处理清楚" : phase == "cancelled" ? "已停止协同" : phase == "done" ? "协同结果已就绪" : phase == "partial" ? "部分完成，请留意说明" : "正在协同处理", systemImage: "square.stack.3d.up")
                        .font(.system(size: 18, weight: .semibold))
                    Text(phase == "plan" ? "正在准备按计划处理" : phase == "running" ? "子任务按依赖并行进行，完成后逐项呈现" : "可展开查看各项产出，已完成内容仍然保留")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                }
                Spacer()
                Text("初步计划").font(.system(size: 10, weight: .medium)).padding(.horizontal, 9).padding(.vertical, 5)
                    .background(SeeSayTheme.well, in: Capsule()).help("当前计划由本地规则生成；发送后自动执行本次计划。")
            }
            ForEach(plan.steps, id: \.id) { step in
                let status = statuses[step.id] ?? .pending
                HStack(spacing: 12) {
                    Image(systemName: status == .succeeded ? "checkmark" : symbol(step.worker))
                        .font(.system(size: 15, weight: .medium)).foregroundStyle(SeeSayTheme.accent)
                        .frame(width: 36, height: 36).background(SeeSayTheme.well, in: RoundedRectangle(cornerRadius: 12))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(title(step.worker)).font(.system(size: 13, weight: .semibold))
                        Text(step.dependencies.isEmpty ? "可独立运行" : "等待 " + step.dependencies.joined(separator: "、"))
                            .font(.system(size: 10)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if status == .running { ProgressView().controlSize(.mini) }
                    Text(phase == "plan" ? "计划中" : label(status))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(status == .failed ? Color.red : SeeSayTheme.muted)
                }
                if let output = outcomes.first(where: { $0.id == step.id }), !output.text.isEmpty {
                    DisclosureGroup("查看产出") { Text(output.text).font(.system(size: 12)).textSelection(.enabled) }
                        .font(.system(size: 11)).padding(.leading, 48)
                }
                Divider().opacity(0.5)
            }
            HStack {
                Label("完成情况检查", systemImage: "checkmark.shield")
                    .font(.system(size: 10)).foregroundStyle(.secondary).help("仅检查任务是否完成及结果是否为空，不代表事实核验。")
                Spacer()
                if phase == "plan" {
                    Button("开始处理", action: confirm).buttonStyle(.borderedProminent).tint(SeeSayTheme.accent)
                } else if phase == "running" {
                    Button("停止协同", action: cancel).buttonStyle(.bordered)
                }
            }
            if phase == "plan" {
                Text("Agent 支持新对话中的文本、截图和可解析附件；现有对话继续即时问答。Research / Tool 未接通。") // SEESAY_FLOW25_CONTEXT_V01
                    .font(.system(size: 10)).foregroundStyle(.secondary)
            }
        }
        .padding(18).background(SeeSayTheme.well.opacity(0.55), in: RoundedRectangle(cornerRadius: 18))
        .accessibilityElement(children: .contain)
    }
}

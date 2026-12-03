// SEESAY_RESUMABLE_STREAM_V04
// SEESAY_PERFORMANCE_LOCAL_SELECTION_03
import Foundation

enum DemoScene: String, CaseIterable, Identifiable {
    case research, translation, comparison

    var id: String { rawValue }
    var title: String {
        switch self {
        case .research: return "研究阅读"
        case .translation: return "双语翻译"
        case .comparison: return "方案对比"
        }
    }
    var symbol: String {
        switch self {
        case .research: return "book.closed"
        case .translation: return "character.bubble"
        case .comparison: return "chart.bar.xaxis"
        }
    }
    var fileName: String { "演示资料_\(title).png" }
    var context: String {
        switch self {
        case .research:
            return "RESEARCH NOTE / 01\n\nContext switching in knowledge work\n\nMoving between tools can interrupt a reader’s train of thought. A contextual assistant lets the reader collect relevant excerpts, ask a focused question, and return to the original material.\n\nDesign hypothesis\nKeep context collection lightweight and make every submission explicit.\n\nIllustrative material · Not a research finding"
        case .translation:
            return "READ ACROSS LANGUAGES / 02\n\nGood tools get out of the way.\n\nInstead of asking people to move their work into another app, bring assistance to the place where the question begins.\n\nKeep the source visible. Keep the user in control.\n\nIllustrative copy for the SeeSay AI demo"
        case .comparison:
            return "WORKFLOW COMPARISON / 03\n\nManual workflow\nCapture → Save → Switch app → Attach → Ask\n\nSeeSay AI concept\nSelect → Ask → Continue working\n\nEvaluation questions\nDoes the user keep their place?\nCan they correct a wrong selection?\nIs it clear what will be submitted?\n\nConcept comparison · No measured performance data"
        }
    }
    var suggestions: [String] {
        switch self {
        case .research: return ["总结这段内容", "解释核心概念", "这对产品设计有什么启发？"]
        case .translation: return ["翻译成自然中文", "解释关键表达", "给我一版中英对照"]
        case .comparison: return ["比较两种工作流", "有哪些待验证的风险？", "整理成演示讲稿"]
        }
    }
}

struct DemoReply: Equatable {
    let body: String
    let source: String
    var isPreset = true
}

/// Deliberately deterministic: replies come only from the displayed sample scene.
/// Real user attachments are never represented as having been understood by a model.
enum OfflineDemo {
    static func reply(question: String, scene: DemoScene?, hasExternalAttachments: Bool, turn: Int) -> DemoReply {
        guard let scene, !hasExternalAttachments else {
            return DemoReply(
                body: "问题和附件已保留在当前会话。\n\n当前是离线预置演示模式，不会调用 AI；不会自动识别、翻译或分析你添加的真实内容。\n\n点击中间的 SeeSay AI 标志，选择「研究阅读」「双语翻译」或「方案对比」，即可体验预置资料的完整问答流程。",
                source: "本地交互演示 · 未分析真实内容"
            )
        }
        let question = question.trimmingCharacters(in: .whitespacesAndNewlines)
        let body: String
        if question.contains("讲稿") || question.contains("演示") {
            body = "你正在看到的是 SeeSay AI 的离线交互演示。\n\n「在阅读中遇到问题时，我直接框选相关内容；多次框选会累积为同一次提问的附件。我可以检查、删除或补充资料，再明确点击发送。回答在原来的悬浮窗展开，读完后收起，继续原来的工作。」\n\n本次展示的回答由预置资料提供。真实模型效果、耗时与商业指标仍需后续验证。"
        } else if question.contains("风险") || question.contains("验证") {
            body = "这份演示资料提示了三个待验证问题：\n\n1. 连续框选时，用户是否理解所有图片属于同一个问题？\n2. 悬浮窗是否遮挡原文，或打断阅读位置？\n3. 用户是否能区分「已添加附件」与「已发送内容」？\n\n可以通过单图、多图、删除重选、追问及返回原文五项任务观察真实行为。当前没有用户测试数据，不能据此宣称效率提升。"
        } else {
            switch scene {
            case .research:
                if question.contains("概念") {
                    body = "「上下文切换」指从当前任务转向另一套工具或信息环境。示例材料讨论的是：读者不仅要移动截图和文字，还要暂时离开自己的阅读过程。\n\nSeeSay AI 探索的设计方向是把收集资料、提问和查看回答放在靠近原任务的位置，同时保留用户对附件和发送时机的控制。\n\n这是设计假设，尚不是经过研究验证的效果。"
                } else if question.contains("启发") || turn > 1 {
                    body = "可以把示例材料转化为三条设计原则：\n\n• 让框选结束即成为可见附件，减少额外确认步骤。\n• 让用户在发送前预览、删除和补充上下文。\n• 把回答放在可收起的浮层，让用户容易回到原任务。\n\n下一步应观察真实用户是否理解这些状态，而不是仅凭界面流畅就判断方案有效。"
                } else {
                    body = "示例材料的核心是：工具之间的切换，可能打断知识工作者的阅读思路。\n\n它提出一个设计假设：让读者在原任务附近收集片段、提出具体问题，再回到资料。\n\n对 SeeSay AI 来说，关键不是替用户自动发送，而是让上下文容易收集、容易检查，并由用户明确提交。"
                }
            case .translation:
                if question.contains("表达") {
                    body = "get out of the way\n这里不是「离开道路」，而是指工具减少干扰，让用户专注于任务。\n\nwhere the question begins\n可以理解为「问题产生的地方」，强调在阅读或工作现场获得帮助。\n\nkeep the user in control\n译为「让用户始终掌握主动权」，包括附件选择、删除和明确发送。"
                } else if question.contains("对照") {
                    body = "Good tools get out of the way.\n好的工具，让你专注于眼前的事。\n\nInstead of asking people to move their work into another app, bring assistance to the place where the question begins.\n与其让人把工作搬到另一个应用，不如把帮助带到问题产生的地方。\n\nKeep the source visible. Keep the user in control.\n让原文始终可见，让用户始终掌握主动权。"
                } else {
                    body = "好的工具，让你专注于眼前的事。\n\n与其让人把工作搬到另一个应用，不如把帮助带到问题产生的地方。\n\n让原文始终可见，让用户始终掌握主动权。\n\n翻译说明：首句采用意译，保留原文轻快、克制的语气；这是针对演示英文资料准备的译文。"
                }
            case .comparison:
                body = "手动工作流\n截图 → 保存 → 切换应用 → 添加附件 → 提问。上下文需要由用户在工具之间搬运。\n\nSeeSay AI 的交互概念\n框选 → 检查附件并提问 → 回到原任务。多个片段可以累积在同一次提问中。\n\n需要保留的控制\n发送前预览、删除误选、取消截图不丢失已有附件，以及可收起的回答区域。\n\n这是概念对比，尚无实测步骤耗时或效率数据。"
            }
        }
        return DemoReply(body: body, source: "预置回答 · 仅基于「\(scene.title)」演示资料")
    }
}

struct ConversationTurn: Identifiable {
    let id: UUID
    let question: String
    let attachmentNames: [String]
    var reply: DemoReply?
    var contextNotes: [String] = []
    var failed = false
    let askedAt: Date?
    init(id:UUID=UUID(),question:String,attachmentNames:[String],reply:DemoReply?=nil,contextNotes:[String]=[],failed:Bool=false,askedAt:Date?=Date()) {
        self.id=id;self.question=question;self.attachmentNames=attachmentNames;self.reply=reply;self.contextNotes=contextNotes;self.failed=failed;self.askedAt=askedAt
    }
}

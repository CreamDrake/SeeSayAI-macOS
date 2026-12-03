// SEESAY_MESSAGE_UX_V056
// SEESAY_GROUNDED_ANSWER_V054
// SEESAY_TOOL_EVIDENCE_V053
// SEESAY_TOOL_TABLE_V052
// SEESAY_TOOL_BRIDGE_V051
// SEESAY_TOOL_LOOP_V05
// SEESAY_RESUMABLE_STREAM_V04
// SEESAY_PERFORMANCE_LOCAL_SELECTION_03
import SwiftUI
import AppKit
import UniformTypeIdentifiers
import ImageIO

@MainActor final class ProjectReadLease {
    let url: URL
    private let didStart: Bool
    init?(url: URL) {
        let started = url.startAccessingSecurityScopedResource()
        guard FileManager.default.isReadableFile(atPath: url.path),
              (try? FileManager.default.contentsOfDirectory(atPath: url.path)) != nil else {
            if started { url.stopAccessingSecurityScopedResource() }
            return nil
        }
        self.url = url
        self.didStart = started
    }
    deinit { if didStart { url.stopAccessingSecurityScopedResource() } }
}

private enum WindowStage {
    case collapsed
    case attachments
    case answer
}

private struct SeeSayAttachment: Identifiable {
    let id = UUID()
    // Exact filename chosen by the user, or the actual filename of a screenshot created by SeeSay AI.
    let fileName: String
    let isImage: Bool
    // Keep a local preview in memory; never uploaded by this prototype.
    var thumbnail: NSImage?
    var isThumbnailLoading = false
    var fileType: AttachmentFileType { AttachmentFileType.resolve(fileName) }
    // Only temporary images created by SeeSayAI may be removed; never the selected originals.
    let ownedTemporaryURL: URL?
    var sourceURL: URL? = nil
    var accessLease: AttachmentAccess? = nil
    var isDemo: Bool = false
}

struct ContentView: View {
    @Environment(\.openSettings) private var openSettings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var question = ""
    @State private var projectReadLease: ProjectReadLease?
    @State private var projectToolTrace = ""
    @State private var turns: [ConversationTurn] = []
    @State private var selectedScene: DemoScene?
    @State private var previewAttachment: SeeSayAttachment?
    @State private var responseTask: Task<Void, Never>?
    @State private var isResponding = false
    @State private var copied = false
    @State private var showScenePicker = false
    @State private var attachments: [SeeSayAttachment] = []
    @State private var showFileImporter = false
    @State private var showAnswer = false
    @State private var activeVisibleHeight: CGFloat = 900

    @AppStorage("SeeSayAI.replyPanelHeight")
    private var replyPanelHeight: Double = 360
    @State private var replyResizeOrigin: CGFloat?
    @State private var isCapturing = false
    @State private var captureError: String?
    @State private var barDropTargeted = false
    @State private var textDropTargeted = false
    @State private var orbDropTargeted = false
    @State private var isImportingDrops = false
    @State private var dropTask: Task<Void, Never>?
    @State private var dropGeneration = UUID()
    @State private var thumbnailJobs: [UUID: UUID] = [:]
    @State private var aiSettings = AISettings.shared
    @State private var showVoiceInput = false
    @State private var submittedContents: [UUID: [AIContentPart]] = [:]
    @State private var responseGeneration = UUID()
    @State private var responseStatus = ""
    @State private var lastCheckpointUptime: Double = 0
    // Explicit Agent selection authorizes this user-initiated run; no extra cloud dialog.
    @AppStorage("SeeSayAI.ExperimentalAgentModeEnabled") private var experimentalAgentModeEnabled = false
    @AppStorage("SeeSayAI.appearance") private var appearance = "system"
    @State private var agentPlan: TaskPlan?
    @State private var agentStatuses: [String: TaskStatus] = [:]
    @State private var agentOutcomes: [StepOutcome] = []
    @State private var agentPhase = "plan"
    @State private var pendingAgentPrompt: String?
    @State private var presence = AppPresence.shared
    @State private var contentSuggestions = ContentSuggestions()
    @State private var showHistory=false
    @State private var conversationID=UUID()
    @State private var quotedContext:String?
    @State private var showSuggestions=true
    @State private var respondingTurnID:UUID?
    @State private var completedTurnID:UUID?
    @State private var completionPulse=false
    @State private var completionTask:Task<Void,Never>?
    @State private var voiceOriginal: String?
    @State private var voiceInsertedDraft: String?
    @State private var voiceDraftPrefix = ""



    private let mint = Color(red: 0.68, green: 0.97, blue: 0.92)
    private let seaGreen = Color(red: 0.38, green: 0.82, blue: 0.56)
    private let aqua = Color(red: 0.54, green: 0.93, blue: 0.87)
    private let logoReservedWidth: CGFloat = 112

    private var stage: WindowStage {
        if showAnswer { return .answer }
        return attachments.isEmpty ? .collapsed : .attachments
    }

    private var panelWidth: CGFloat {
        stage == .collapsed ? 570 : 920
    }

    private var answerHeightLimit: CGFloat {
        // Reserve room for the other controls and window margins.
        return max(120, activeVisibleHeight - 354 - (quotedContext == nil ? 0:38))
    }

    private var effectiveAnswerHeight: CGFloat {
        let upper = answerHeightLimit
        let lower = min(180, upper)

        return min(
            upper,
            max(lower, CGFloat(replyPanelHeight))
        )
    }

    private var panelHeight: CGFloat {
        switch stage {
        case .collapsed: return (voiceOriginal != nil && question == voiceInsertedDraft ? 284 : 258) + (quotedContext == nil ? 0:38) + (experimentalAgentModeEnabled ? 40 : 0)
        case .attachments: return (suggestions.isEmpty ? 406 : 446) + (voiceOriginal != nil && question == voiceInsertedDraft ? 26 : 0) + (quotedContext == nil ? 0:38) + (experimentalAgentModeEnabled ? 40 : 0)
        case .answer:
            return min(
                max(1, activeVisibleHeight - 24),
                effectiveAnswerHeight + 330 + (quotedContext == nil ? 0:38) + (experimentalAgentModeEnabled ? 40 : 0)
            )
        }
    }

    private func updateDisplayMetrics() {
        let screen: NSScreen?
        if let frame = presence.captureMainWindow?.frame {
            screen = NSScreen.screens.max(by: {
                let a = $0.visibleFrame.intersection(frame)
                let b = $1.visibleFrame.intersection(frame)
                return a.width * a.height < b.width * b.height
            })
        } else {
            screen = NSScreen.main
        }

        guard let screen else { return }
        let height = screen.visibleFrame.height

        if abs(activeVisibleHeight - height) > 0.5 {
            activeVisibleHeight = height
        }
    }

    private var canSend: Bool {
        !question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        || !attachments.isEmpty
    }

    var body: some View {
        uiDialogs
    }

    private var uiBase: some View {
        VStack(spacing: 0) {
            if !showAnswer {
                VStack(spacing:8) {
                    modeSelector.fixedSize()
                    HStack {
                    Text("SeeSay AI")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(SeeSayTheme.accent)
                        .padding(.horizontal, 9).padding(.vertical, 6)
                        .background(AuroraChromeSurface(shape: Capsule()))
                        .floatingRelief(0.7)
                        .overlay(SeeSayWindowDragHandle())
                    Spacer()
                    HStack(spacing: 5) {
                        Circle().fill(Color(red: 0.31, green: 0.61, blue: 0.48)).frame(width: 4, height: 4)
                        Text(aiSettings.configuration.enabled ? (aiSettings.hasCredential(for: aiSettings.configuration) ? aiSettings.configuration.provider.shortName + " 已启用" : "待填密钥") : "离线演示").font(.system(size: 10, weight: .medium))
                    }.foregroundStyle(SeeSayTheme.accent)
                        .padding(.horizontal, 8).padding(.vertical, 5).background(AuroraChromeSurface(shape: Capsule())).floatingRelief(0.7)
                    Button { presence.sleep() } label: { Image(systemName: "moon.zzz").padding(5).background(AuroraChromeSurface(shape: Circle())).floatingRelief(0.7) }
                        .buttonStyle(AuroraPressStyle()).help("休眠；唤醒快捷键："+ShortcutManager.shared.label(.wake)).accessibilityLabel("休眠")
                    SettingsLink { Image(systemName: "slider.horizontal.3").padding(5).background(AuroraChromeSurface(shape: Circle())).floatingRelief(0.7) }
                        .buttonStyle(AuroraPressStyle()).help("AI 设置 · ⌘,")
                        .accessibilityLabel("AI 设置")
                }
                    }
                .frame(height: 72)
                .padding(.horizontal, 3).padding(.bottom, 20)
            }
            if showAnswer {
                answerPanel
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)).combined(with: .scale(scale: 0.985, anchor: .bottom)))
                    .padding(.bottom, 16)
            }

            if stage == .attachments {
                suggestionBar.padding(.bottom, 16)
            }

            if let quotedContext {
                HStack(spacing:8) {
                    Image(systemName:"text.quote")
                    Text(quotedContext).font(.system(size:11)).lineLimit(1)
                    Spacer()
                    Button { self.quotedContext=nil } label: { Image(systemName:"xmark.circle.fill") }.buttonStyle(.plain)
                }.padding(9).background(AuroraChromeSurface(shape:RoundedRectangle(cornerRadius:10))).padding(.bottom,8)
            }
            if experimentalAgentModeEnabled {
                projectToolControls.padding(.bottom, 5)
            }
            inputAndAttachments
                .padding(.bottom, stage == .collapsed ? 16 : 26)
            if stage == .collapsed, let original = voiceOriginal, question == voiceInsertedDraft {
                Button("恢复语音原始转写") {
                    question = voiceDraftPrefix + (voiceDraftPrefix.isEmpty ? "" : " ") + original
                    voiceOriginal = nil; voiceInsertedDraft = nil
                }.font(.system(size: 10)).buttonStyle(AuroraPressStyle())
                    .padding(6).background(SeeSayTheme.surface, in: Capsule()).padding(.bottom, 5)
            }
            CapabilityCaption()
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 18)
        .frame(width: panelWidth, height: panelHeight)
        .background(Color.clear)
        .coordinateSpace(name: "SeeSayMaterialStage")
        .environment(\.seeSayMaterialSceneSize, CGSize(width:panelWidth,height:panelHeight))
        .background(FloatingWindowSetup())
        .environment(\.colorScheme,AppAppearance.shared.scheme(appearance))
        .background(SeeSayAppearanceBridge(selection:appearance))
        // Window resizing or presentation changes must not
        // destroy an active conversation or temporary attachments.
        // Explicit reset and application termination own cleanup.

    }

    private var uiPresentation: some View {
        uiBase
        .sheet(item: $previewAttachment) { item in
            attachmentPreview(item)
        }
        .animation(reduceMotion ? nil : .spring(response: 0.48, dampingFraction: 0.92), value: stage)
        .onAppear {
            updateDisplayMetrics()

            refreshContentSuggestions()
        }
    }

    private var uiDisplayObservers: some View {
        uiPresentation
        .onReceive(
            NotificationCenter.default.publisher(
                for: NSWindow.didChangeScreenNotification
            )
        ) { notification in
            guard let window = notification.object as? NSWindow,
                  window === presence.captureMainWindow,
                  !FloatingWindowDrag.shared.isDragging else { return }
            updateDisplayMetrics()
        }
        .onReceive(
            NotificationCenter.default.publisher(
                for: .seeSayDisplaySettled
            )
        ) { _ in
            updateDisplayMetrics()
        }
        .onReceive(
            NotificationCenter.default.publisher(
                for: NSApplication.didChangeScreenParametersNotification
            )
        ) { _ in
            updateDisplayMetrics()
        }
    }

    private var uiEventObservers: some View {
        uiDisplayObservers
        .onChange(of: attachments.map(\.id)) { _, _ in
            showSuggestions=true
            refreshContentSuggestions()
        }
        .onChange(of: aiSettings.configuration) { _, _ in
            refreshContentSuggestions()
        }
        .onChange(of: aiSettings.credentialRevision) { _, _ in
            refreshContentSuggestions()
        }
        .onChange(of:isImportingDrops) { _, importing in if !importing { refreshContentSuggestions() } }
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.willTerminateNotification)) { _ in archiveCurrentConversation() }
        .onChange(of: [isResponding, isCapturing, isImportingDrops, contentSuggestions.loading, previewAttachment != nil, showFileImporter, showScenePicker, showHistory]) { _, values in
            presence.setBusy("content", values.contains(true))
        }
        .onReceive(NotificationCenter.default.publisher(for: .seeSaySleepRequested)) { _ in
            contentSuggestions.cancel()
            ScreenshotSelector.shared.cancelForSleep()
            if isResponding { cancelResponse() }
            showVoiceInput = false; VoiceInputController.shared.stop()
            dropTask?.cancel(); dropGeneration = UUID(); isImportingDrops = false
            previewAttachment = nil; showScenePicker = false; showFileImporter = false;showHistory=false
            for token in thumbnailJobs.values { FileThumbnailService.shared.cancel(token) }
            thumbnailJobs.removeAll()
            for index in attachments.indices { attachments[index].isThumbnailLoading = false }
        }
        .onReceive(NotificationCenter.default.publisher(for: .seeSayCredentialsCleared)) { note in
            guard note.object == nil || note.object as? String == aiSettings.configuration.credentialAccount else { return }
            refreshContentSuggestions()
            if isResponding { cancelResponse() }
            showVoiceInput = false; VoiceInputController.shared.stop()
        }
        .onReceive(NotificationCenter.default.publisher(for: .seeSayWakeRequested)) { _ in refreshContentSuggestions() }
        .onReceive(NotificationCenter.default.publisher(for:.seeSayVoiceRequested)) { _ in guard !isCapturing,!isImportingDrops else { return };showHistory=false;showVoiceInput.toggle() }
        .onReceive(NotificationCenter.default.publisher(for:.seeSayHistoryRequested)) { _ in guard !isCapturing else { return };archiveCurrentConversation();showVoiceInput=false;showHistory.toggle() }
        .onReceive(NotificationCenter.default.publisher(for:.seeSayCollapseRequested)) { _ in showAnswer=false }
        .onReceive(NotificationCenter.default.publisher(for: .seeSaySettingsRequested)) { _ in openSettings() }
        .onReceive(NotificationCenter.default.publisher(for: .seeSayDemoSceneRequested)) { note in
            if let raw = note.object as? String,
               let scene = DemoScene(rawValue: raw) {
                selectDemoScene(scene)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .seeSayResetRequested)) { _ in resetConversation() }
        .onReceive(NotificationCenter.default.publisher(for: .seeSayCaptureRequested)) { _ in
            startScreenshotSelection()
        }
    }

    private var uiDialogs: some View {
        uiEventObservers
        .alert("需要处理", isPresented: Binding(
            get: { captureError != nil },
            set: { if !$0 { captureError = nil } }
        )) {
            Button("确定", role: .cancel) { captureError = nil }
        } message: {
            Text(captureError ?? "")
        }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [.item],
            allowsMultipleSelection: true
        ) { result in
            switch result {
            case .success(let urls):
                addFiles(urls)
            case .failure(let error):
                if (error as NSError).code != NSUserCancelledError {
                    captureError = "无法添加附件：\(error.localizedDescription)"
                }
            }
        }
    }

    // The attachments are in the same mint-colored InputBar, not in a row below it.
    // Images/screenshots occupy the left half; documents occupy the right half.
    // The center is reserved for the circular logo at every window width.
    private var inputAndAttachments: some View {
        let hasAttachments = !attachments.isEmpty
        let barWidth = panelWidth - 40    // matches the parent horizontal padding
        let sideWidth = (barWidth - 36 - logoReservedWidth) / 2

        return InputBarFrame(width: barWidth, hasAttachments: hasAttachments) {
            VStack(spacing: 1) {
                NativeInputRow(text: $question,
                    canSend: canSend && !isResponding && !isImportingDrops,
                    isGenerating: isResponding,
                    didComplete: completedTurnID != nil && !isResponding,
                    onPause: cancelResponse,
                    canCapture: !isCapturing && !isImportingDrops, canRecord: !isCapturing,
                    onCapture: startScreenshotSelection, onFiles: { showFileImporter = true },
                    onVoice: { showHistory=false;showVoiceInput.toggle() },
                    onHistory: { archiveCurrentConversation();showVoiceInput=false;showHistory.toggle() }, onSend: { sendQuestion() })
                .frame(width: barWidth, height: 54)
                .popover(isPresented:Binding(get:{showHistory || showVoiceInput},set:{ if !$0 { showHistory=false;showVoiceInput=false } }),arrowEdge:.bottom) {
                    if showHistory {
                        ConversationHistoryView(canOpen:!isResponding,quote:{ item,excerpt in
                            restoreConversation(item);quotedContext=excerpt
                            NotificationCenter.default.post(name:.seeSayFocusQuestion,object:nil)
                        },explain:{ item,excerpt in
                            restoreConversation(item);quotedContext=nil
                            sendQuestion(promptOverride:"请进一步解释这段内容，用通俗语言并举一个例子：\n"+excerpt)
                        },open:restoreConversation)
                            .environment(\.colorScheme,AppAppearance.shared.scheme(appearance))
                    } else {
                        VoiceInputView(onTranscribed:{ original in
                            if question != voiceInsertedDraft { voiceDraftPrefix=question }
                            voiceOriginal=original
                            question=voiceDraftPrefix+(voiceDraftPrefix.isEmpty ? "":" ")+original
                            voiceInsertedDraft=question
                        },onInsert: { text,original in
                            guard question==voiceInsertedDraft,voiceOriginal==original else { return }
                            question=voiceDraftPrefix+(voiceDraftPrefix.isEmpty ? "":" ")+text
                            voiceInsertedDraft=question
                        },onClose:{ showVoiceInput=false })
                        .environment(\.colorScheme,AppAppearance.shared.scheme(appearance))
                        .onAppear { voiceDraftPrefix=question;voiceOriginal=nil;voiceInsertedDraft=nil }
                        .background(SeeSayAppearanceBridge(selection:appearance))
                    }
                }

                if hasAttachments {
                    HStack(spacing: 0) {
                        attachmentStrip(attachments.filter { $0.isImage })
                            .frame(width: sideWidth, height: 102)

                        Color.clear.frame(width: logoReservedWidth, height: 102)

                        attachmentStrip(attachments.filter { !$0.isImage })
                            .frame(width: sideWidth, height: 102)
                    }
                    .padding(.bottom, 7).padding(.horizontal, 18)
                    .transition(.opacity)
                }
            }
        } brand: {
            VStack(spacing: 6) {
            Button { showScenePicker.toggle() } label: {
                AuroraOrb(isWorking: isResponding)
            }
            .buttonStyle(AuroraPressStyle())
            .popover(isPresented: $showScenePicker, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("离线演示 · 选择预置资料")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)
                    ForEach(DemoScene.allCases) { scene in
                        Button { selectDemoScene(scene) } label: {
                            Label(scene.title, systemImage: scene.symbol)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 5)
                        }
                    }
                    Divider()
                    Button("新对话", action: resetConversation)
                    if !turns.isEmpty {
                        Button("展开回答") { showScenePicker = false; showAnswer = true }
                    }
                }
                .buttonStyle(.borderless)
                .padding(16)
                .frame(width: 220)
                .environment(\.colorScheme,AppAppearance.shared.scheme(appearance))
            }
            .fixedSize().frame(width: 88, height: 88)
            .contentShape(Circle())
            .accessibilityLabel("SeeSay AI 演示场景")
            .accessibilityIdentifier("demoScenes")
            .help("选择预置演示资料，或开始新对话")
            .onDrop(of: DroppedAttachmentLoader.acceptedTypeIdentifiers, isTargeted: $orbDropTargeted) { importDroppedItems($0) }
            if hasAttachments {
                Text("\(attachments.filter { $0.isImage }.count) 图片 · \(attachments.filter { !$0.isImage }.count) 文件")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(SeeSayTheme.muted)
                    .padding(.horizontal, 6).padding(.vertical, 3)
                    .background(SeeSayTheme.surface, in: Capsule()).floatingRelief(0.5)
                    .allowsHitTesting(false)
            }
            }
        }
        .foregroundStyle(SeeSayTheme.ink)
        .animation(reduceMotion ? nil : .spring(response: 0.48, dampingFraction: 0.86), value: hasAttachments)
        .contentShape(Rectangle())
        .overlay(alignment: .top) {
            SeeSayDropVortex(active: barDropTargeted || textDropTargeted || orbDropTargeted)
                .frame(width:barWidth,height:88)
        }
        .overlay(alignment: .topLeading) {
            if barDropTargeted || textDropTargeted || orbDropTargeted || isImportingDrops {
                HStack(spacing:6) {
                    if isImportingDrops { ProgressView().controlSize(.mini) }
                    else { Image(systemName:"square.and.arrow.down") }
                    Text(isImportingDrops ? "正在添加附件…" : "松开以添加文件或图片")
                        .font(.system(size:11,weight:.medium))
                }
                .foregroundStyle(SeeSayTheme.accent)
                .padding(.horizontal,10).padding(.vertical,6)
                .background(AuroraChromeSurface(shape:Capsule()))
                .padding(.leading,18).offset(y:74)
                .allowsHitTesting(false)
                .accessibilityLabel(isImportingDrops ? "正在添加附件" : "松开以添加文件或图片")
            }
        }
        .onDrop(of: DroppedAttachmentLoader.acceptedTypeIdentifiers, isTargeted: $barDropTargeted) { importDroppedItems($0) }
    }

    private func attachmentStrip(_ items: [SeeSayAttachment]) -> some View {
        AttachmentCarousel(items: items, label: items.first?.isImage == false ? "文件附件" : "图片附件") { item in
            AttachmentCard(item: item, onPreview: { previewAttachment = item }, onDelete: { removeAttachment(item) })
        }
    }

    private func capabilityHint(_ text: String) -> some View {
        AuroraCapability(text: text, symbol: text == "框选传图" ? "viewfinder" : text == "双语翻译" ? "character.bubble" : "doc.text")
    }

    private func selectProjectReadFolder() {
        // NSHomeDirectory() points into the app container when sandboxed.
        // Resolve the login user's actual home only for validating this one selected folder.
        guard let loginHome = NSHomeDirectoryForUser(NSUserName()) else {
            captureError = "无法确定系统登录用户的主目录，请检查账号环境。"
            return
        }
        let expected = URL(fileURLWithPath: loginHome, isDirectory: true)
            .appendingPathComponent("AI-Projects/SeeSay-AI", isDirectory: true)
            .resolvingSymlinksInPath().standardizedFileURL
        let panel = NSOpenPanel()
        panel.message = "选择 SeeSay-AI 主目录；本次读取到的文本可能发送给你选择的大模型服务。"
        panel.prompt = "授权本次读取"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = expected
        panel.begin { result in
            Task { @MainActor in
                guard result == .OK, let url = panel.url else { return }
                guard url.resolvingSymlinksInPath().standardizedFileURL.path == expected.path else {
                    captureError = "只能选择 ~/AI-Projects/SeeSay-AI 项目主目录。"
                    return
                }
                guard let lease = ProjectReadLease(url: url) else {
                    captureError = "macOS 未授予读取目录权限，请再次选择该文件夹。"
                    return
                }
                projectReadLease = lease
                projectToolTrace = "目录已授权；可使用下方“测试读取”确认本机访问。"
            }
        }
    }

    private func verifyLocalProjectRead() {
        guard let lease = projectReadLease else {
            captureError = "尚未授权 SeeSay-AI 项目目录。"
            return
        }
        do {
            let output = try ProjectReadTools.execute(name: "project_read",
                argumentsJSON: "{\"path\":\"02_Product_Definition/PRD.md\"}", root: lease.url)
            projectToolTrace = "本机读取成功：PRD.md（" + String(output.count) + " 字符）；可继续提问。"
        } catch {
            projectToolTrace = "本机读取失败：" + error.localizedDescription
            captureError = projectToolTrace
        }
    }

    private var projectToolControls: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 7) {
                Image(systemName: projectReadLease == nil ? "folder.badge.questionmark" : "checkmark.shield")
                Text(projectReadLease == nil ? "项目工具：未授权" : "项目工具：本次会话已授权")
                    .font(.system(size: 10, weight: .medium))
                    .lineLimit(1)
                Spacer(minLength: 2)
                if projectReadLease != nil {
                    Button("测试读取") { verifyLocalProjectRead() }
                        .accessibilityIdentifier("testProjectRead")
                }
                Button(projectReadLease == nil ? "选择项目文件夹" : "撤销") {
                    if projectReadLease != nil {
                        projectReadLease = nil
                        projectToolTrace = "已撤销项目读取权限。"
                    } else { selectProjectReadFolder() }
                }
                .accessibilityIdentifier("allowProjectReadTools")
            }
            if !projectToolTrace.isEmpty {
                Text(projectToolTrace).font(.system(size: 9))
                    .lineLimit(1).foregroundStyle(.secondary)
                    .allowsHitTesting(false)
            }
        }
        .font(.system(size: 10))
        .buttonStyle(.borderless)
        .disabled(isResponding)
        .padding(.horizontal, 8).padding(.vertical, 5)
        .background(SeeSayTheme.well.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
        .help("仅限 SeeSay-AI 主目录，只读；模型可使用读取内容进行本次对话。关闭 Agent 模式或退出 App 即撤销授权。")
    }

    private var modeSelector: some View {
        SeeSayModeSelector(isAgent: $experimentalAgentModeEnabled)
        .disabled(isResponding)
        .help("Agent 协同支持新对话中的文本、截图与可解析附件；当前对话继续即时问答。") // SEESAY_FLOW25_CONTEXT_V01
        .onChange(of: experimentalAgentModeEnabled) { _, enabled in
            if !enabled && !isResponding { projectReadLease = nil; agentPlan = nil; pendingAgentPrompt = nil; if turns.isEmpty { showAnswer = false } }
        }
    }

    private var answerPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 9) {
                Label("SeeSay AI", systemImage: "sparkles")
                    .font(.system(size: 14, weight: .semibold)).floatingRelief(0.7)
                    .overlay(SeeSayWindowDragHandle())
                Text(aiSettings.configuration.enabled && !isOfflinePresetScene ? "真实回答" : "离线预置演示")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(SeeSayTheme.accent)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(AuroraChromeSurface(shape: Capsule()))
                Spacer()
                Button { presence.sleep() } label: { Image(systemName: "moon.zzz").padding(5).background(AuroraChromeSurface(shape: Circle())).floatingRelief(0.7) }
                    .buttonStyle(AuroraPressStyle()).help("休眠；唤醒快捷键："+ShortcutManager.shared.label(.wake)).accessibilityLabel("休眠")
                SettingsLink { Image(systemName: "slider.horizontal.3").padding(5).background(AuroraChromeSurface(shape: Circle())).floatingRelief(0.7) }
                    .buttonStyle(AuroraPressStyle()).help("AI 设置 · ⌘,").accessibilityLabel("AI 设置")
                Button {
                    let content = turns.map { "问：\($0.question)\n\($0.reply?.source ?? "")\n\($0.reply?.body ?? "")" }.joined(separator: "\n\n")
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(content, forType: .string)
                    copied = true
                } label: { Image(systemName: copied ? "checkmark" : "doc.on.doc").padding(5).background(AuroraChromeSurface(shape: Circle())).floatingRelief(0.7) }
                .buttonStyle(AuroraPressStyle()).help(copied ? "已复制" : "复制对话（含演示标注）")
                .accessibilityLabel("复制对话")
                Button { showAnswer = false } label: {
                    Image(systemName: "minus").frame(width: 34, height: 34).contentShape(Rectangle()).background(AuroraChromeSurface(shape: Circle())).floatingRelief(0.7)
                }
                .buttonStyle(.plain).keyboardShortcut("m",modifiers:[.command,.shift]).help("收起回答，保留当前会话")
                .accessibilityLabel("收起回答")
            }
            .frame(height: 34)
            .overlay(alignment: .center) { modeSelector.fixedSize() }
            .padding(8).background(AuroraChromeSurface(shape: RoundedRectangle(cornerRadius: 12))).floatingRelief()
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 18) {
                        if let plan = agentPlan {
                            AgentCollaborationPanel(plan: plan, statuses: agentStatuses, phase: agentPhase, outcomes: agentOutcomes,
                                confirm: approveAgentPlan, cancel: cancelResponse)
                                .id("agentExecution")
                        }
                        ForEach(turns) { turn in
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(alignment: .top) {
                                    Text("你").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                                    if let askedAt = turn.askedAt {
                                        Text(askedAt, format: .dateTime.year().month().day().hour().minute().second())
                                            .font(.system(size: 10)).foregroundStyle(.secondary)
                                    }
                                    Text(turn.question).font(.system(size: 13, weight: .medium))
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    Button {
                                        NSPasteboard.general.clearContents()
                                        NSPasteboard.general.setString(turn.question, forType: .string)
                                    } label: {
                                        Image(systemName: "doc.on.doc")
                                            .font(.system(size: 12, weight: .medium))
                                            .frame(width: 28, height: 28)
                                            .background(AuroraChromeSurface(shape: Circle()))
                                    }
                                    .buttonStyle(AuroraPressStyle())
                                    .help("复制这条提问")
                                    .accessibilityLabel("复制这条提问")
                                }
                                if !turn.attachmentNames.isEmpty {
                                    Text("上下文 · " + turn.attachmentNames.joined(separator: "、"))
                                        .font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(2)
                                }
                                if !turn.contextNotes.isEmpty {
                                    Text(turn.contextNotes.joined(separator: "\n")).font(.system(size: 10)).foregroundStyle(.secondary)
                                }
                                if let reply = turn.reply {
                                    HStack(spacing: 8) {
                                        Text(reply.source).font(.system(size: 10, weight: .medium))
                                            .foregroundStyle(SeeSayTheme.accent)
                                        Spacer(minLength: 4)
                                        Button {
                                            NSPasteboard.general.clearContents()
                                            NSPasteboard.general.setString(reply.body, forType: .string)
                                        } label: {
                                            Label("复制回答", systemImage: "doc.on.doc")
                                                .font(.system(size: 10, weight: .medium))
                                                .padding(.horizontal, 8).padding(.vertical, 5)
                                                .background(AuroraChromeSurface(shape: Capsule()))
                                        }
                                        .buttonStyle(AuroraPressStyle())
                                        .disabled(reply.body.isEmpty)
                                        .help("复制当前回答的全部文字")
                                        .accessibilityLabel("复制这条回答")
                                    }
                                    RichAnswerView(text:reply.body,selectable:!isResponding || turn.id != turns.last?.id,onExplain:{ excerpt in
                                        quotedContext=nil
                                        sendQuestion(promptOverride:"请进一步解释这段内容，用通俗语言并举一个例子：\n"+excerpt)
                                    }) { excerpt in
                                        quotedContext=excerpt
                                        NotificationCenter.default.post(name:.seeSayFocusQuestion,object:nil)
                                    }
                                    if completedTurnID == turn.id && !turn.failed {
                                        let evidenceIncomplete = reply.body.contains("本次未能形成可核验的项目分析") ||
                                            reply.body.contains("本轮资料不足") ||
                                            reply.body.contains("未完成已要求的本机工具操作") ||
                                            reply.body.contains("本轮未获得任何成功的本机工具回执")
                                        Label(evidenceIncomplete ? "任务未完成 · 证据不足" : "回答已就绪",
                                              systemImage: evidenceIncomplete ? "exclamationmark.circle" : "checkmark.circle.fill")
                                            .font(.system(size:11,weight:.medium)).foregroundStyle(SeeSayTheme.accent)
                                    }
                                    if isResponding && turn.id == turns.last?.id {
                                        HStack(spacing: 8) {
                                            ProgressView().controlSize(.mini)
                                            Text("正在生成…").font(.system(size: 10)).foregroundStyle(.secondary)
                                            Button("停止", action: cancelResponse).buttonStyle(AuroraPressStyle())
                                        }
                                    } else if turn.failed && submittedContents[turn.id] != nil {
                                        Button(turn.reply?.body.isEmpty == false ? "从快照继续" : "恢复任务") {
                                            retryTurn(turn.id)
                                        }.buttonStyle(AuroraPressStyle())
                                            .disabled(isResponding || isImportingDrops || !aiSettings.configuration.enabled)
                                    }
                                } else {
                                    HStack(spacing: 8) {
                                        ProgressView().controlSize(.small)
                                        Text(responseStatus.isEmpty ? "正在呈现预置回答…" : responseStatus).font(.system(size: 12)).foregroundStyle(.secondary)
                                        Button("取消", action: cancelResponse).buttonStyle(AuroraPressStyle())
                                    }
                                }
                            }
                            .padding(16).frame(maxWidth: .infinity, alignment: .leading)
                            .background(SeeSayAnswerSurface())
                            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(SeeSayTheme.edge, lineWidth: 0.8))
                            .overlay(RoundedRectangle(cornerRadius:16).strokeBorder(SeeSayTheme.accent.opacity(completionPulse && completedTurnID==turn.id ? 0.85:0),lineWidth:2))
                            .id(turn.id)
                        }
                        Color.clear.frame(height: 1).id("conversationEnd")
                    }
                }
                .onChange(of: turns.count) { _, _ in
                    if isResponding && agentPlan != nil { proxy.scrollTo("agentExecution", anchor: .top) }
                    else { proxy.scrollTo("conversationEnd", anchor: .bottom) }
                }
                .onChange(of: isResponding) { _, _ in
                    if isResponding && agentPlan != nil { proxy.scrollTo("agentExecution", anchor: .top) }
                    else { proxy.scrollTo("conversationEnd", anchor: .bottom) }
                }
            }
            .scrollIndicators(.visible)
            .background(SeeSayTheme.well.opacity(0.3), in: RoundedRectangle(cornerRadius: 18))
            .clipShape(RoundedRectangle(cornerRadius: 15))

            HStack {
                Spacer()
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(SeeSayTheme.accent)
                Text("向下扩大 · 向上缩小回答区")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .frame(height: 20)
            .contentShape(Rectangle())
            .help("上下拖动调整回答区高度")
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { value in
                        if replyResizeOrigin == nil {
                            replyResizeOrigin = effectiveAnswerHeight
                        }
                        let base = replyResizeOrigin ?? effectiveAnswerHeight
                        replyPanelHeight = Double(
                            min(
                                answerHeightLimit,
                                max(min(180, answerHeightLimit), base + value.translation.height)
                            )
                        )
                    }
                    .onEnded { _ in
                        replyResizeOrigin = nil
                    }
            )
            suggestionBar
        }
        .padding(18)
        .frame(height: effectiveAnswerHeight)
        .background(SeeSayPanelSurface())
    }

    private var suggestionBar: some View {
        VStack(alignment:.leading,spacing:7) {
            if !attachments.isEmpty || !suggestions.isEmpty {
                HStack(spacing:8) {
                    Button { showSuggestions.toggle() } label: {
                        Label("你可能想问",systemImage:"sparkles")
                            .font(.system(size:11,weight:.medium))
                            .padding(.horizontal,10).padding(.vertical,6)
                            .background(AuroraChromeSurface(shape:Capsule()))
                    }.buttonStyle(AuroraPressStyle()).accessibilityIdentifier("suggestedQuestionsToggle")
                    if contentSuggestions.loading { ProgressView().controlSize(.mini) }
                    if contentSuggestions.canChooseSource {
                        Button(contentSuggestions.showingQuick ? "用内容联想":"回到即时联想") {
                            if contentSuggestions.showingQuick { contentSuggestions.showCloud() } else { contentSuggestions.showQuick() }
                        }.buttonStyle(.borderless).font(.system(size:11)).foregroundStyle(SeeSayTheme.accent)
                            .accessibilityIdentifier("suggestionSourceToggle")
                    }
                    Spacer()
                    Image(systemName:showSuggestions ? "chevron.up":"chevron.down").font(.system(size:9)).foregroundStyle(.secondary)
                }
            }
            if showSuggestions,!suggestions.isEmpty {
                ScrollView(.horizontal,showsIndicators:false) {
                    HStack(spacing:7) {
                        ForEach(suggestions,id:\.self) { suggestion in
                            Button { sendQuestion(promptOverride:suggestion) } label: {
                                Text(suggestion).font(.system(size:12,weight:.medium)).lineLimit(1)
                                    .padding(.horizontal,12).padding(.vertical,8)
                                    .foregroundStyle(SeeSayTheme.ink)
                                    .background(AuroraChromeSurface(shape:Capsule())).floatingRelief(0.45)
                            }.buttonStyle(AuroraPressStyle()).disabled(isResponding || isImportingDrops || isCapturing)
                                .help("直接提问："+suggestion).accessibilityHint("立即发送并显示回答")
                        }
                    }.padding(.vertical,3)
                }
            }
        }
    }
    private var suggestions:[String] {
        if let scene=selectedScene,!attachments.contains(where:{ !$0.isDemo }) { return scene.suggestions }
        if !contentSuggestions.questions.isEmpty { return contentSuggestions.questions }
        if let last=turns.last,last.reply != nil,!last.failed { return ["用一个例子说明","继续展开核心观点","给我可执行的步骤"] }
        return []
    }
    private func refreshContentSuggestions(force:Bool=false) {
        guard presence.awake,!isImportingDrops else { return }
        guard !isOfflinePresetScene else { contentSuggestions.clear();return }
        let config=aiSettings.configuration
        let files=attachments.map { AIFileInput(name:$0.fileName,url:$0.sourceURL,lease:$0.accessLease,sampleText:$0.isDemo ? selectedScene?.context:nil) }
        let identity=attachments.map(\.id.uuidString).joined()+config.baseURL+config.model+String(aiSettings.credentialRevision)
        contentSuggestions.refresh(files:files,identity:identity,config:config,key:try? aiSettings.credential(for:config),force:force)
    }

    // All attached material must be built-in preset content, never a real user file.
    private var isOfflinePresetScene: Bool {
        selectedScene != nil && !attachments.isEmpty && attachments.allSatisfy { $0.isDemo }
    }

    // Heuristic deliberately favors direct model execution; selecting Agent mode
    // does NOT require multi-worker calls for a normal text request.
    private static func needsCollaborativeExecution(_ prompt: String) -> Bool {
        let lower = prompt.lowercased()
        let explicit = ["多agent", "多 agent", "multi-agent", "多个agent", "多智能体", "协同执行", "并行worker", "多个worker", "分工协作", "交叉核查", "分配给不同"]
        return explicit.contains { lower.contains($0) }
    }

    private func sendQuestion(promptOverride: String? = nil) {
        guard (canSend || promptOverride != nil), !isResponding, !isImportingDrops, !isCapturing else { return }
        let trimmed = (promptOverride ?? question).trimmingCharacters(in: .whitespacesAndNewlines)
        let basePrompt=trimmed.isEmpty ? "请分析所添加的附件":trimmed
        let prompt=quotedContext.map { "关于上一段回答中的内容：\n> "+$0+"\n\n我的追问："+basePrompt } ?? basePrompt
        // Explicit local-file tasks need a user-approved directory; never silently answer them as a no-tool chatbot.
        if aiSettings.configuration.enabled && attachments.isEmpty &&
            ToolCallingRuntime.requiresProjectEvidence(prompt) &&
            (!experimentalAgentModeEnabled || projectReadLease == nil) {
            captureError = "当前问题涉及本机项目的实际状态。请切换 Agent 模式并在输入栏上方授权 SeeSay-AI 项目目录，才能以真实文件回答。"
            return
        }
        // Explicit Agent mode is opt-in. Simple requests can keep the Quick Answer path.
        // SEESAY_FLOW25_CONTEXT_V01: new Agent conversations may use real user attachments.
        // Existing conversations and offline preset scenes retain their proven path.
        // SEESAY_FLOW25_STABILITY_01: single-model tasks must keep the full model capability.
        // Explicit collaboration or attached materials are routed to the Agent runtime.
        agentPlan = nil; pendingAgentPrompt = nil
        // SEESAY_AGENT_UI_FIX_V03: local preset scenes never require cloud consent.
        if aiSettings.configuration.enabled && !isOfflinePresetScene {
            let files = attachments.map { item in
                AIFileInput(name: item.fileName, url: item.sourceURL, lease: item.accessLease,
                    sampleText: item.isDemo ? selectedScene?.context : nil)
            }
            let names = attachments.map(\.fileName)
            beginLiveQuestion(prompt:prompt,names:names,files:files,preserveDraft:promptOverride != nil)
            return
        }
        let reply = OfflineDemo.reply(question: prompt, scene: selectedScene,
                                      hasExternalAttachments: attachments.contains { !$0.isDemo }, turn: turns.count + 1)
        let turn = ConversationTurn(question: prompt, attachmentNames: attachments.map(\.fileName))
        QuestionPersonalization.shared.record(question:prompt,families:attachments.map { $0.fileType.family })
        quotedContext=nil
        respondingTurnID=turn.id;completedTurnID=nil
        turns.append(turn); if promptOverride == nil { question = "" }; copied = false; showAnswer = true; isResponding = true
        responseStatus = "正在呈现预置回答…"
        responseGeneration = UUID()
        responseTask = Task { @MainActor in
            do { try await Task.sleep(for: .milliseconds(450)) } catch { return }
            guard !Task.isCancelled, let index = turns.firstIndex(where: { $0.id == turn.id }) else { return }
            turns[index].reply = reply; isResponding = false;responseDidFinish()
        }
    }

    private func prepareAgentPlan(prompt: String) {
        let generation = responseGeneration
        let draftAtStart=question
        Task { @MainActor in
            do {
                let names = attachments.map(\.fileName)
                let plan = try await SecretaryPlanner().createPlan(for: AgentInput(request: prompt, attachments: names))
                guard responseGeneration == generation, !isResponding, turns.isEmpty,
                      experimentalAgentModeEnabled, question == draftAtStart else { return }
                agentPlan = plan; pendingAgentPrompt = prompt
                agentStatuses = [:]; agentOutcomes = []; agentPhase = "plan"
                replyPanelHeight = max(replyPanelHeight, Double(min(answerHeightLimit, 520)))
                showAnswer = true
                approveAgentPlan()
            } catch { captureError = error.localizedDescription }
        }
    }

    private func approveAgentPlan() {
        guard let prompt=pendingAgentPrompt,!isResponding,turns.isEmpty,
              experimentalAgentModeEnabled,aiSettings.configuration.enabled,presence.awake else { return }
        beginExperimentalAgentQuestion(prompt:prompt)
    }

    // Sending in explicitly selected Agent mode starts the bounded text-only run.
    private func beginExperimentalAgentQuestion(prompt: String) {
        let config = aiSettings.configuration
        let key: String
        do { _ = try config.endpoint(); key = try aiSettings.credential(for: config) }
        catch { captureError = error.localizedDescription; return }
        let files = attachments.map { item in
            AIFileInput(name: item.fileName, url: item.sourceURL, lease: item.accessLease,
                        sampleText: item.isDemo ? selectedScene?.context : nil)
        }
        let names = attachments.map(\.fileName)
        QuestionPersonalization.shared.record(question:prompt,families:names.map { AttachmentFileType.resolve($0).family })
        quotedContext=nil
        let turn = ConversationTurn(question: prompt, attachmentNames: names)
        respondingTurnID=turn.id;completedTurnID=nil
        turns.append(turn)
        question = ""; copied = false; showAnswer = true; isResponding = true
        agentPhase = "running"; pendingAgentPrompt = nil
        responseStatus = files.isEmpty ? "正在按计划调度 Worker…" : "正在准备 Agent 上下文…"
        let generation = UUID(); responseGeneration = generation
        submittedContents[turn.id] = [.text(prompt)]
        checkpointIfDue(force: true)
        responseTask = Task { @MainActor in
            defer { if responseGeneration == generation { isResponding = false;responseDidFinish() } }
            do {
                let prepared: PreparedAIContext?
                if files.isEmpty { prepared = nil }
                else {
                    let preparation = Task.detached(priority: .userInitiated) {
                        try AttachmentContext.prepare(question: prompt, files: files)
                    }
                    prepared = try await withTaskCancellationHandler(
                        operation: { try await preparation.value },
                        onCancel: { preparation.cancel() })
                }
                try Task.checkCancellation()
                guard responseGeneration == generation,
                      let current = turns.firstIndex(where: { $0.id == turn.id }) else { return }
                turns[current].contextNotes = prepared?.notes ?? []
                responseStatus = "正在按计划调度 Worker…"
                let result = try await ExperimentalAgentRuntime.runApprovedText(
                    prompt: prompt, configuration: config, credential: key,
                    preparedContext: prepared, attachmentNames: names,
                    onProgress: { id, status in
                        await MainActor.run {
                            guard responseGeneration == generation else { return }
                            agentStatuses[id] = status
                        }
                    }, onOutcome: { output in
                        await MainActor.run {
                            guard responseGeneration == generation else { return }
                            if let index = agentOutcomes.firstIndex(where: { $0.id == output.id }) { agentOutcomes[index] = output }
                            else { agentOutcomes.append(output) }
                            agentStatuses[output.id] = output.status
                            if output.status == .succeeded,
                                let index = turns.firstIndex(where: { $0.id == turn.id }) {
                                let completed = agentOutcomes.filter { $0.status == .succeeded }
                                turns[index].reply = DemoReply(body: completed.map {
                                    "[\($0.worker.rawValue)] \($0.text)"
                                }.joined(separator: "\n\n"), source: "Agent 已完成步骤快照", isPreset: false)
                                checkpointIfDue(force: true)
                            }
                        }
                    })
                try Task.checkCancellation()
                guard responseGeneration == generation,
                      let index = turns.firstIndex(where: { $0.id == turn.id }) else { return }
                agentOutcomes = result.steps
                agentPhase = result.accepted ? "done" : "partial"
                let notes = result.concerns.isEmpty ? "" :
                    "\n\n未完成的子任务：" + result.concerns.joined(separator: "；")
                let text = result.answer.isEmpty ? "未获得可用的 Worker 回答。" : result.answer
                turns[index].failed = !result.accepted
                turns[index].reply = DemoReply(body: text + notes,
                    source: "实验性多 Agent · " + config.model, isPreset: false)
            } catch is CancellationError { return }
            catch {
                guard responseGeneration == generation,
                      let index = turns.firstIndex(where: { $0.id == turn.id }) else { return }
                agentPhase = "partial"
                turns[index].failed = true
                let partial = turns[index].reply?.body ?? ""
                turns[index].reply = DemoReply(body: partial, source: "Agent 中断，可恢复已完成步骤", isPreset: false)
                turns[index].contextNotes.append("任务中断：" + error.localizedDescription)
                checkpointIfDue(force: true)
            }
        }
    }

    private func liveHistory(before id: UUID) -> [AIMessage] {
        var messages: [AIMessage] = []
        let prior = turns.prefix(while: { $0.id != id }).filter { !$0.failed && $0.reply?.isPreset == false }.suffix(4)
        for turn in prior {
            guard let content = submittedContents[turn.id], let reply = turn.reply else { continue }
            messages.append(AIMessage(role: "user", content: content))
            messages.append(AIMessage(role: "assistant", content: [.text(reply.body)]))
        }
        return messages
    }

    private func beginLiveQuestion(prompt: String, names: [String], files: [AIFileInput], prepared: [AIContentPart]? = nil, preserveDraft: Bool = false) {
        // The user has authorized direct model calls for send, suggestions and retries.
        let config = aiSettings.configuration
        let key: String
        do { _ = try config.endpoint(); key = try aiSettings.credential(for: config) }
        catch { captureError = error.localizedDescription; return }
        QuestionPersonalization.shared.record(question:prompt,families:names.map { AttachmentFileType.resolve($0).family })
        let toolLease = experimentalAgentModeEnabled ? projectReadLease : nil
        let authorizedTools = toolLease != nil
        projectToolTrace = authorizedTools ? "本轮将向模型提供项目工具。" : "本轮未授权项目工具，使用普通模型。"
        quotedContext=nil
        let turn = ConversationTurn(question: prompt, attachmentNames: names)
        respondingTurnID=turn.id;completedTurnID=nil
        turns.append(turn); if prepared == nil && !preserveDraft { question = "" }; copied = false; showAnswer = true; isResponding = true
        checkpointIfDue(force: true)
        responseStatus = "正在本机准备资料…"
        let generation = UUID(); responseGeneration = generation
        responseTask = Task { @MainActor in
            defer {
                withExtendedLifetime(toolLease) {}
                if responseGeneration == generation { isResponding = false;responseDidFinish() }
            }
            do {
                let context: PreparedAIContext
                if let prepared { context = PreparedAIContext(parts: prepared, notes: ["重试此前提交的同一份内容"] ) }
                else {
                    let preparation = Task.detached(priority: .userInitiated) { try AttachmentContext.prepare(question: prompt, files: files) }
                    context = try await withTaskCancellationHandler(operation: { try await preparation.value }, onCancel: { preparation.cancel() })
                }
                try Task.checkCancellation()
                guard responseGeneration == generation, let index = turns.firstIndex(where: { $0.id == turn.id }) else { return }
                turns[index].contextNotes = context.notes
                submittedContents[turn.id] = context.parts
                let retained = Set(turns.suffix(6).map(\.id))
                submittedContents = submittedContents.filter { retained.contains($0.key) }
                responseStatus = config.provider.shortName + " 正在生成回答…"
                let writeText: (String) -> Void = { text in
                    guard responseGeneration == generation, let current = turns.firstIndex(where: { $0.id == turn.id }) else { return }
                    turns[current].reply = DemoReply(body: text,
                        source: config.provider.shortName + " · " + config.model + (authorizedTools ? " · 本机工具" : ""), isPreset: false)
                    checkpointIfDue()
                }
                let answer: String
                if authorizedTools {
                    answer = try await ToolCallingRuntime.run(config: config, key: key,
                        history: liveHistory(before: turn.id), content: context.parts,
                        root: toolLease!.url,
                        originalQuestion: prompt,
                        requestedTool: ToolCallingRuntime.explicitToolName(in: prompt),
                        requireEvidence: ToolCallingRuntime.requiresProjectEvidence(prompt),
                        requiredTools: ToolCallingRuntime.namedTools(in: prompt),
                        onUpdate: writeText, onStatus: { status in
                            guard responseGeneration == generation else { return }
                            responseStatus = status
                        }, onTrace: { status in
                            guard responseGeneration == generation else { return }
                            projectToolTrace = status
                            // Store execution receipts in the conversation checkpoint.
                            // Status text contains no API credentials or file bodies.
                            if status.contains("本机工具执行成功") ||
                                status.contains("本机工具已拒绝") ||
                                status.contains("证据校验拦截") ||
                                status.contains("来源校验") {
                                if let index = turns.firstIndex(where: { $0.id == turn.id }) {
                                    turns[index].contextNotes.append("工具回执：" + status)
                                    checkpointIfDue(force: true)
                                }
                            }
                        })
                } else {
                    answer = try await QwenClient.stream(config: config, key: key,
                        history: liveHistory(before: turn.id), content: context.parts, onUpdate: writeText)
                }
                try Task.checkCancellation()
                guard responseGeneration == generation, let current = turns.firstIndex(where: { $0.id == turn.id }) else { return }
                turns[current].reply = DemoReply(body: answer, source: config.provider.shortName + " · " + config.model, isPreset: false)
            } catch is CancellationError { return }
            catch {
                guard responseGeneration == generation, let index = turns.firstIndex(where: { $0.id == turn.id }) else { return }
                if submittedContents[turn.id] == nil {
                    turns.remove(at: index)
                    if question.isEmpty { question = prompt }
                    captureError = error.localizedDescription
                } else {
                    let partial = turns[index].reply?.body ?? ""
                    turns[index].failed = true
                    turns[index].reply = DemoReply(body: partial,
                        source: "连接中断，可从快照继续 · " + config.provider.shortName, isPreset: false)
                    turns[index].contextNotes.append("请求中断：" + error.localizedDescription)
                    checkpointIfDue(force: true)
                }
            }
        }
    }

    private func retryTurn(_ id: UUID) {
        guard !isResponding, aiSettings.configuration.enabled,
              let turn = turns.first(where: { $0.id == id }) else { return }
        if !turn.attachmentNames.isEmpty {
            captureError = "上次请求包含附件。为了避免丢失或误用附件，请重新添加原文件后提交新问题。已有回答已保存。"
            return
        }
        if let plan = agentPlan, turn.id == turns.last?.id {
            resumeAgentTurn(id, plan: plan)
        } else {
            resumeTextTurn(id)
        }
    }

    private func resumeTextTurn(_ id: UUID) {
        guard let index = turns.firstIndex(where: { $0.id == id }) else { return }
        let config = aiSettings.configuration
        let key: String
        do { key = try aiSettings.credential(for: config) }
        catch { captureError = error.localizedDescription; return }
        let prefix = turns[index].reply?.body ?? ""
        let prompt = turns[index].question
        let baseHistory = liveHistory(before: id)
        let resumedHistory: [AIMessage] = prefix.isEmpty ? baseHistory :
            baseHistory + [AIMessage(role:"user",content:[.text(prompt)]),
                           AIMessage(role:"assistant",content:[.text(prefix)])]
        let resumePrompt = prefix.isEmpty ? prompt :
            "请从上一条尚未完成的回答末尾继续，不要重述已写出的部分；只生成新增的后续内容。"
        turns[index].failed = false
        turns[index].contextNotes.removeAll { $0.hasPrefix("请求中断：") }
        isResponding = true; respondingTurnID = id; completedTurnID = nil
        let generation = UUID(); responseGeneration = generation
        checkpointIfDue(force:true)
        responseTask = Task { @MainActor in
            defer { if responseGeneration == generation { isResponding=false; responseDidFinish() } }
            do {
                let next = try await QwenClient.stream(config:config,key:key,history:resumedHistory,
                    content:[.text(resumePrompt)]) { fragment in
                    guard responseGeneration==generation,
                          let current=turns.firstIndex(where:{$0.id==id}) else { return }
                    turns[current].reply = DemoReply(body:mergeContinuation(prefix,fragment),
                        source:config.provider.shortName+" · "+config.model, isPreset:false)
                    checkpointIfDue()
                }
                try Task.checkCancellation()
                guard responseGeneration==generation,
                      let current=turns.firstIndex(where:{$0.id==id}) else { return }
                turns[current].reply = DemoReply(body:mergeContinuation(prefix,next),
                    source:config.provider.shortName+" · "+config.model,isPreset:false)
            } catch is CancellationError { return }
            catch {
                guard responseGeneration==generation,
                      let current=turns.firstIndex(where:{$0.id==id}) else { return }
                turns[current].failed=true
                turns[current].contextNotes.append("请求中断："+error.localizedDescription)
                checkpointIfDue(force:true)
            }
        }
    }

    private func resumeAgentTurn(_ id: UUID, plan: TaskPlan) {
        guard let index=turns.firstIndex(where:{$0.id==id}) else { return }
        let config=aiSettings.configuration
        let key: String
        do { key=try aiSettings.credential(for:config) }
        catch { captureError=error.localizedDescription; return }
        let saved=agentOutcomes.filter { $0.status == .succeeded }
        let prompt=turns[index].question
        turns[index].failed=false
        isResponding=true; respondingTurnID=id; completedTurnID=nil
        agentPhase="running"
        let generation=UUID(); responseGeneration=generation
        checkpointIfDue(force:true)
        responseTask=Task { @MainActor in
            defer { if responseGeneration==generation { isResponding=false;responseDidFinish() } }
            do {
                let result=try await ExperimentalAgentRuntime.runApprovedText(
                    prompt:prompt,configuration:config,credential:key,
                    onProgress:{ step,status in
                        await MainActor.run {
                            guard responseGeneration==generation else { return }
                            agentStatuses[step]=status
                        }
                    },onOutcome:{ outcome in
                        await MainActor.run {
                            guard responseGeneration==generation else { return }
                            if let i=agentOutcomes.firstIndex(where:{$0.id==outcome.id}) { agentOutcomes[i]=outcome }
                            else { agentOutcomes.append(outcome) }
                            if outcome.status == .succeeded { checkpointIfDue(force:true) }
                        }
                    },resumePlan:plan,completedOutcomes:saved)
                try Task.checkCancellation()
                guard responseGeneration==generation,
                    let current=turns.firstIndex(where:{$0.id==id}) else { return }
                agentOutcomes=result.steps
                agentPhase=result.accepted ? "done":"partial"
                turns[current].failed = !result.accepted
                turns[current].reply=DemoReply(body:result.answer,source:"Agent 恢复执行 · "+config.model,isPreset:false)
            } catch is CancellationError { return }
            catch {
                guard responseGeneration==generation,
                    let current=turns.firstIndex(where:{$0.id==id}) else { return }
                turns[current].failed=true
                agentPhase="partial"
                turns[current].contextNotes.append("任务中断："+error.localizedDescription)
                checkpointIfDue(force:true)
            }
        }
    }

    private func cancelResponse() {
        let wasAgent = agentPlan != nil && agentPhase == "running"
        if wasAgent {
            agentPhase = "cancelled"
            for step in agentPlan?.steps ?? [] where agentStatuses[step.id] != .succeeded && agentStatuses[step.id] != .failed {
                agentStatuses[step.id] = .cancelled
            }
            if let index = turns.indices.last {
                let available = agentOutcomes.filter { $0.status == .succeeded }
                let text = available.isEmpty ? "任务已取消，尚无完成的子任务。问题和附件仍保留。" : available.map { "[\($0.worker.rawValue)] \($0.text)" }.joined(separator: "\n\n")
                turns[index].reply = DemoReply(body: text, source: "协同已停止 · 仅保留已完成内容", isPreset: false)
                turns[index].failed = true
                if question.isEmpty { question = turns[index].question }
                submittedContents.removeValue(forKey: turns[index].id)
            }
        }
        responseGeneration = UUID(); responseTask?.cancel()
        if !wasAgent, let last = turns.last {
            if last.reply == nil, let index = turns.indices.last {
                turns[index].failed = true
                turns[index].reply = DemoReply(body: "", source: "已暂停，可从快照继续", isPreset: false)
            } else if last.reply?.isPreset == false, let index = turns.indices.last {
                turns[index].failed = true
                turns[index].reply = DemoReply(body: last.reply!.body, source: "已停止生成", isPreset: false)
            }
        }
        isResponding = false
        checkpointIfDue(force: true)
        responseDidFinish()
    }

    private func archiveCurrentConversation() {
        ConversationHistory.shared.save(id: conversationID, turns: turns,
            activeTurnID: isResponding ? respondingTurnID : nil,
            agentPlan: agentPlan, agentOutcomes: agentOutcomes)
    }
    private func checkpointIfDue(force: Bool = false) {
        let uptime = ProcessInfo.processInfo.systemUptime
        guard force || uptime - lastCheckpointUptime >= 1.5 else { return }
        lastCheckpointUptime = uptime
        archiveCurrentConversation()
    }
    private func mergeContinuation(_ existing: String, _ next: String) -> String {
        if existing.isEmpty { return next }
        let suffix = String(existing.suffix(240))
        let head = String(next.prefix(240))
        let upper = min(suffix.count, head.count)
        if upper > 0 {
            for length in stride(from: upper, through: 1, by: -1) {
                if suffix.hasSuffix(String(head.prefix(length))) {
                    return existing + String(next.dropFirst(length))
                }
            }
        }
        return existing + next
    }
    private func restoreConversation(_ archived:ArchivedConversation) {
        guard !isResponding,!isCapturing else { return }
        resetConversation();conversationID=archived.id
        turns=archived.turns.map { value in
            ConversationTurn(id:value.id,question:value.question,attachmentNames:value.attachmentNames,
                reply:DemoReply(body:value.answer,source:value.source,isPreset:value.isPreset),
                contextNotes:value.attachmentNames.isEmpty ? []:["历史恢复仅含文字，原附件未保留。"],failed:value.failed,askedAt:value.askedAt)
        }
        submittedContents=Dictionary(uniqueKeysWithValues:turns.map { ($0.id,[AIContentPart.text($0.question)]) })
        if let last = archived.turns.last {
            agentPlan = last.agentPlan
            agentOutcomes = last.agentOutcomes ?? []
            agentStatuses = Dictionary(uniqueKeysWithValues: agentOutcomes.map { ($0.id, $0.status) })
            agentPhase = agentPlan == nil ? "plan" : "partial"
        }
        showHistory=false;showAnswer=true
    }
    private func responseDidFinish() {
        archiveCurrentConversation()
        guard let last=turns.last,last.id==respondingTurnID,!last.failed,
              let reply=last.reply,!reply.isPreset,!reply.body.isEmpty else { return }
        completedTurnID=last.id;completionTask?.cancel()
        // Completion feedback for successful online answers, including Agent runs.
        // Fallback prevents silent completion when a named system sound is absent.
        if let sound = NSSound(named: "Glass") ?? NSSound(named: "Hero") {
            sound.volume = 0.85
            sound.play()
        } else { NSSound.beep() }
        completionPulse=false
        withAnimation(reduceMotion ? nil : .easeIn(duration: 0.15)) { completionPulse=true }
        completionTask=Task { @MainActor in
            try? await Task.sleep(for:.milliseconds(100))
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? nil:.easeOut(duration:1.2)) { completionPulse=false }
        }
    }

    private func removeAttachment(_ item: SeeSayAttachment) {
        if let token = thumbnailJobs.removeValue(forKey: item.id) { FileThumbnailService.shared.cancel(token) }
        attachments.removeAll { $0.id == item.id }
        if let url = item.ownedTemporaryURL { try? FileManager.default.removeItem(at: url) }
        if !attachments.contains(where: \.isDemo) { selectedScene = nil }
    }

    private func resetConversation() {
        guard !isCapturing else { return }
        archiveCurrentConversation();conversationID=UUID();quotedContext=nil;completedTurnID=nil;showHistory=false
        agentPlan = nil; pendingAgentPrompt = nil; agentStatuses = [:]; agentOutcomes = []
        showScenePicker = false
        contentSuggestions.clear(); voiceOriginal = nil; voiceInsertedDraft = nil
        showVoiceInput = false
        VoiceInputController.shared.reset()
        responseGeneration = UUID()
        submittedContents = [:]
        dropTask?.cancel()
        dropGeneration = UUID()
        isImportingDrops = false
        responseTask?.cancel()
        for token in thumbnailJobs.values { FileThumbnailService.shared.cancel(token) }
        thumbnailJobs.removeAll()
        for item in attachments { if let url = item.ownedTemporaryURL { try? FileManager.default.removeItem(at: url) } }
        attachments = []
        selectedScene = nil
        turns = []
        question = ""
        showAnswer = false
        isResponding = false
        copied = false
    }

    private func selectDemoScene(_ scene: DemoScene) {
        showScenePicker = false

        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(240))
            guard presence.awake else { return }
            loadScene(scene)
            presence.wake()
        }
    }

    private func loadScene(_ scene: DemoScene) {
        guard !isCapturing else { return }
        resetConversation()
        selectedScene = scene
        let image = NSImage(size: NSSize(width: 1000, height: 680), flipped: true) { rect in
            NSColor(calibratedRed: 0.95, green: 0.99, blue: 0.97, alpha: 1).setFill()
            rect.fill()
            let text = "SeeSay AI · SAMPLE MATERIAL\n\n" + scene.context
            let style = NSMutableParagraphStyle()
            style.lineSpacing = 6
            (text as NSString).draw(in: NSRect(x: 60, y: 50, width: 880, height: 580), withAttributes: [
                .font: NSFont.systemFont(ofSize: 22), .foregroundColor: NSColor.darkGray, .paragraphStyle: style
            ])
            return true
        }
        attachments = [SeeSayAttachment(fileName: scene.fileName, isImage: true, thumbnail: image, ownedTemporaryURL: nil, isDemo: true)]
        question = scene.suggestions[0]
    }

    @discardableResult
    private func addFiles(_ urls: [URL], ownsTemporaryFiles: Bool = false) -> Int {
        guard !isCapturing else { return 0 }
        var added = 0
        for url in urls {
            guard attachments.count < 12 else { captureError = "每次最多添加 12 个附件，请先删除部分附件。"; break }
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            do {
                let values = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
                guard values.isRegularFile == true else { captureError = "请选择文件，暂不支持添加文件夹。"; continue }
                guard (values.fileSize ?? 0) <= 50 * 1024 * 1024 else { captureError = "附件「\(url.lastPathComponent)」超过 50 MB，请选择较小的文件。"; continue }
                let isImage = AttachmentFileType.resolve(url.lastPathComponent).family == .image || (try? url.resourceValues(forKeys: [.contentTypeKey]).contentType?.conforms(to: .image)) == true
                var thumbnail: NSImage?
                if isImage, let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                   let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceThumbnailMaxPixelSize: 1400,
                    kCGImageSourceCreateThumbnailWithTransform: true
                   ] as CFDictionary) {
                    thumbnail = NSImage(cgImage: image, size: .zero)
                }
                let item = SeeSayAttachment(fileName: url.lastPathComponent, isImage: isImage,
                    thumbnail: thumbnail, isThumbnailLoading: thumbnail == nil,
                    ownedTemporaryURL: ownsTemporaryFiles ? url : nil, sourceURL: url, accessLease: AttachmentAccess(url))
                attachments.append(item)
                if thumbnail == nil {
                    let id = item.id
                    thumbnailJobs[id] = FileThumbnailService.shared.generate(for: url) { image in
                        thumbnailJobs.removeValue(forKey: id)
                        guard let index = attachments.firstIndex(where: { $0.id == id }) else { return }
                        attachments[index].thumbnail = image
                        attachments[index].isThumbnailLoading = false
                        if previewAttachment?.id == id { previewAttachment = attachments[index] }
                    }
                }
                if ownsTemporaryFiles { ScreenshotSession.ownedURLs.insert(url) }
                added += 1
            } catch { captureError = "无法读取附件「\(url.lastPathComponent)」：\(error.localizedDescription)" }
        }
        return added
    }

    private func importDroppedItems(_ providers: [NSItemProvider]) -> Bool {
        guard !isCapturing, !isImportingDrops else { return false }
        let supported = providers.filter { DroppedAttachmentLoader.accepts($0) }
        guard !supported.isEmpty else { return false }
        let available = max(0, 12 - attachments.count)
        guard available > 0 else {
            captureError = "每次最多添加 12 个附件，请先删除部分附件。"
            return true
        }
        isImportingDrops = true
        let generation = UUID()
        dropGeneration = generation
        dropTask = Task { @MainActor in
            defer { if dropGeneration == generation { isImportingDrops = false } }
            var failures: [String] = []
            for provider in supported.prefix(available) {
                guard !Task.isCancelled else { return }
                do {
                    let input = try await DroppedAttachmentLoader.load(provider,
                        into: ScreenshotSession.directory.appendingPathComponent("DroppedImages", isDirectory: true))
                    guard !Task.isCancelled else { DroppedAttachmentLoader.discardIfOwned(input); return }
                    if addFiles([input.url], ownsTemporaryFiles: input.ownsTemporaryFile) == 0 {
                        DroppedAttachmentLoader.discardIfOwned(input)
                    }
                } catch { failures.append(error.localizedDescription) }
            }
            guard !Task.isCancelled else { return }
            if !failures.isEmpty { captureError = "部分附件未能添加：" + failures.prefix(2).joined(separator: "；") }
            else if supported.count > available { captureError = "每次最多 12 个附件，已添加可容纳的附件。" }
        }
        return true
    }

    private func attachmentPreview(_ item: SeeSayAttachment) -> some View {
        VStack(spacing: 16) {
            HStack {
                Text(item.fileName).font(.system(size: 14, weight: .semibold)).lineLimit(2)
                Spacer()
                Button("完成") { previewAttachment = nil }.keyboardShortcut(.cancelAction)
            }
            if let thumbnail = item.thumbnail {
                Image(nsImage: thumbnail).resizable().scaledToFit().frame(width: 640, height: 420)
            } else {
                AttachmentTypeIcon(type: item.fileType).frame(width: 300, height: 180)
                if item.isThumbnailLoading { ProgressView("正在生成内容缩略图…").controlSize(.small) }
                Text(item.isThumbnailLoading ? "文件已添加，预览正在本机生成。" : "未能生成内容缩略图，已显示文件类型图标。预览可用性与 AI 内容解析分别处理。")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
            }
            Text(item.isDemo ? "预置演示资料 · 不代表真实研究结论" : "预览在本机生成；真实回答模式下，附件会自动生成简短联想，点击问题即可发送。")
                .font(.system(size: 11)).foregroundStyle(.secondary)
        }
        .padding(24).frame(width: 688).environment(\.colorScheme,AppAppearance.shared.scheme(appearance))
    }

    private func storeScreenshot(_ image: NSImage) throws {
        let directory = ScreenshotSession.directory
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH-mm-ss-SSS"
        let url = directory.appendingPathComponent("截图 \(formatter.string(from: Date()))-\(UUID().uuidString.prefix(4)).png")
        guard let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff),
              let data = bitmap.representation(using: .png, properties: [:]) else { throw CaptureFailure.emptyImage }
        try data.write(to: url, options: .atomic)
        ScreenshotSession.ownedURLs.insert(url)
        var preview: NSImage?
        if let source = CGImageSourceCreateWithURL(url as CFURL, nil),
           let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 1400,
            kCGImageSourceCreateThumbnailWithTransform: true
           ] as CFDictionary) {
            preview = NSImage(cgImage: cgImage, size: .zero)
        }
        attachments.append(SeeSayAttachment(fileName: url.lastPathComponent, isImage: true, thumbnail: preview, ownedTemporaryURL: url, sourceURL: url))
    }

    private func startScreenshotSelection() {
        guard !isCapturing, !isImportingDrops else { return }
        guard attachments.count < 12 else {
            captureError = "每次最多添加 12 个附件，请先删除部分附件。"
            return
        }

        showVoiceInput = false
        VoiceInputController.shared.stop()
        isCapturing = true
        presence.beginCapturePresentation()

        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(260))
            defer {
                presence.endCapturePresentation()
                isCapturing = false
                }
            do {
                try await ScreenshotSelector.shared.captureContinuous { image in
                    guard presence.awake, attachments.count < 12 else { return false }
                    try storeScreenshot(image)
                    // Each attachment is saved before the next selection.
                    return attachments.count < 12
                }
            } catch {
                CaptureDiagnostics.record("capture-failed \((error as NSError).domain):\((error as NSError).code)")
                captureError = error.localizedDescription
            }
        }
    }

}

private struct AttachmentCard: View {
    let item: SeeSayAttachment
    let onPreview: () -> Void
    let onDelete: () -> Void
    @Environment(\.attachmentActivationDeadline) private var activationDeadline
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Button {
            guard Date.timeIntervalSinceReferenceDate >= activationDeadline else { return }
            onPreview()
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                ZStack(alignment: .bottomLeading) {
                    if let image = item.thumbnail {
                        if item.isImage { Image(nsImage: image).resizable().scaledToFill() }
                        else { Image(nsImage: image).resizable().scaledToFit().frame(maxWidth: .infinity).background(.white) }
                    } else { AttachmentTypeIcon(type: item.fileType) }
                    if item.thumbnail != nil && !item.isImage {
                        Text(item.fileType.badge).font(.system(size: 6.5, weight: .semibold)).foregroundStyle(Color(nsColor:SeeSayTheme.mintInk))
                            .padding(.horizontal, 3).padding(.vertical, 2)
                            .background(.white.opacity(0.94), in: RoundedRectangle(cornerRadius: 3))
                            .padding(2)
                    }
                    if item.isThumbnailLoading {
                        ProgressView().controlSize(.mini).padding(3)
                            .background(.white.opacity(0.8), in: Circle()).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    }
                }
                .frame(width: 64, height: 42).clipped()
                .clipShape(RoundedRectangle(cornerRadius: 7))
                Text(item.fileName).font(.system(size: 10, weight: .semibold)).foregroundStyle(SeeSayTheme.readableInk(scheme))
                    .lineLimit(2).truncationMode(.middle)
                    .frame(width: 64, height: 24, alignment: .topLeading)
            }
            .padding(6).frame(width: 76, height: 82)
            .background(SeeSayTheme.cardSurface(scheme), in: RoundedRectangle(cornerRadius: 11))
            .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(.white.opacity(0.9), lineWidth: 0.8)).floatingRelief(0.6)
            .contentShape(RoundedRectangle(cornerRadius: 11))
        }
        .buttonStyle(AuroraPressStyle())
        .accessibilityLabel("预览附件：\(item.fileName)")
        .overlay(alignment: .topTrailing) {
            Button {
                guard Date.timeIntervalSinceReferenceDate >= activationDeadline else { return }
                onDelete()
            } label: {
                Image(systemName: "xmark").font(.system(size: 8, weight: .bold))
                    .foregroundStyle(Color.black.opacity(0.66))
                    .frame(width: 19, height: 19).background(.white, in: Circle())
                    .overlay(Circle().strokeBorder(.black.opacity(0.06), lineWidth: 0.6))
                    .shadow(color: .black.opacity(0.08), radius: 2, y: 1)
            }
            .buttonStyle(AuroraPressStyle())
            .accessibilityLabel("删除附件：\(item.fileName)")
            .offset(x: 2, y: -2)
        }
        .help(item.fileName)
    }
}

private struct FloatingWindowSetup: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { WindowView() }
    func updateNSView(_ nsView: NSView, context: Context) {}
    private final class WindowView: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            AppPresence.shared.register(window)
        }
    }
}

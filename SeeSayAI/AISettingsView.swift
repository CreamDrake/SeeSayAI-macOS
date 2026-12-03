import SwiftUI

struct AISettingsView: View {
    @AppStorage("SeeSayAI.appearance") private var appearance = "system"
    @AppStorage("SeeSayAI.idleSleepSeconds") private var idleSeconds = 45.0
    @State private var showShortcuts=false
    @State private var draft = AISettings.shared.configuration
    @State private var key = ""
    @State private var status = ""
    @State private var testing = false
    @State private var testTask: Task<Void, Never>?
    @State private var hasKey = false
    @State private var serviceDrafts: [AIServiceProvider: AIConfiguration] = [:]

    var body: some View {
        ScrollView {
        VStack(alignment: .leading, spacing: 17) {
            HStack(spacing: 12) {
                Image(systemName: "sparkles").font(.system(size: 27, weight: .light)).foregroundStyle(SeeSayTheme.accent)
                VStack(alignment: .leading, spacing: 4) {
                    Text("SeeSay AI").font(.system(size: 21, weight: .semibold))
                    Text("选择模型服务，理解你的截图和资料").font(.system(size: 12)).foregroundStyle(.secondary)
                }
            }
            Picker("外观", selection: $appearance) {
                Text("跟随 macOS").tag("system")
                Text("浅色").tag("light")
                Text("深色").tag("dark")
            }.pickerStyle(.segmented)
            HStack {
                Text("无操作休眠").font(.system(size:13))
                Spacer()
                TextField("秒",value:$idleSeconds,format:.number.precision(.fractionLength(0)))
                    .textFieldStyle(.roundedBorder).frame(width:70)
                    .accessibilityIdentifier("idleSleepSeconds").background(TextInputHitRegion())
                Text("秒").font(.system(size:12))
            }
            Text("0 为不自动休眠，最长 7200 秒。生成回答、截图和导入期间保持唤醒。")
                .font(.system(size:11)).foregroundStyle(.secondary)
            DisclosureGroup(isExpanded:$showShortcuts) {
                ShortcutSettingsView().padding(.top,8)
            } label: { Label("快捷键",systemImage:"keyboard").font(.system(size:13,weight:.medium)) }
            .padding(12).background(SeeSayTheme.surface,in:RoundedRectangle(cornerRadius:12))
            Picker("回答模式", selection: $draft.enabled) {
                Text("离线预置演示").tag(false)
                Text("真实回答").tag(true)
            }.pickerStyle(.segmented)
            Picker("模型服务", selection: Binding(get: { draft.provider }, set: selectProvider)) {
                ForEach(AIServiceProvider.allCases) { provider in Text(provider.title).tag(provider) }
            }.pickerStyle(.segmented).disabled(testing)
                .accessibilityIdentifier("modelService")
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(draft.provider == .qwen ? "百炼服务节点" : "DeepSeek 官方节点").font(.system(size: 12, weight: .medium))
                    Spacer()
                    if draft.provider == .qwen { Menu("选择地域") {
                        Button("华北 2 · 北京") { draft.baseURL = "https://dashscope.aliyuncs.com/compatible-mode/v1"; refreshKeyState() }
                        Button("新加坡") { draft.baseURL = "https://dashscope-intl.aliyuncs.com/compatible-mode/v1"; refreshKeyState() }
                    }.fixedSize() }
                }
                TextField("HTTPS Base URL", text: $draft.baseURL).textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("qwenBaseURL").background(TextInputHitRegion())
                Text(draft.provider == .qwen ? "也可粘贴百炼业务空间专属 Base URL。密钥、模型和地域需对应。" : "使用 DeepSeek 官方 API Key，与百炼密钥分开使用。不会自动切换或转发到其他服务。")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                HStack {
                    Text("模型 ID").font(.system(size: 12, weight: .medium))
                    Spacer()
                    Menu("常用模型") {
                        if draft.provider == .qwen {
                        Button("qwen3.7-plus · 均衡") { draft.model = "qwen3.7-plus" }
                        Button("qwen3.8-flash · 轻量") { draft.model = "qwen3.8-flash" }
                        Button("qwen3-vl-plus · 视觉") { draft.model = "qwen3-vl-plus" }
                        } else {
                            Button("deepseek-flash · 图文") { draft.model = "deepseek-flash" }
                            Button("deepseek-v4-pro · 文字") { draft.model = "deepseek-v4-pro" }
                        }
                    }.fixedSize()
                }
                TextField(draft.provider.defaultModel, text: $draft.model).textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("qwenModel").background(TextInputHitRegion())
                Text(draft.provider == .qwen ? "实际可用模型以你的百炼业务空间为准。" : "截图与图片请选 deepseek-flash；也可手动填写当前账号可用的模型 ID。")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                Text("API Key").font(.system(size: 12, weight: .medium))
                SecureField(hasKey ? "本次运行已提供；留空保持，输入可替换" : "粘贴\(draft.provider.shortName) API Key", text: $key)
                    .textFieldStyle(.roundedBorder).accessibilityIdentifier("qwenAPIKey").background(TextInputHitRegion())
                Toggle("开启深度思考", isOn: $draft.thinking).font(.system(size: 12))
            }.padding(17).background(SeeSayTheme.surface, in: RoundedRectangle(cornerRadius: 16))
                .disabled(testing)
            Text("我们不会保存你的 API Key。它仅在本次运行内存中临时使用，不写入钥匙串、配置或日志，退出后清空。连接偏好可保留。启用真实回答并填写本次密钥后，上传附件会自动调用模型生成简短联想；点击问题或发送即调用模型，不再逐次确认。历史问答仅保存在本机，不保存附件原文件或密钥；使用偏好仅记录任务类别。")
                .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 9) {
                Button(testing ? "正在测试…" : "测试连接", action: testConnection).disabled(testing)
                    .accessibilityIdentifier("testQwenConnection")
                if testing { ProgressView().controlSize(.small) }
                Spacer()
                Button("本次使用", action: save).buttonStyle(.borderedProminent).tint(SeeSayTheme.accent).disabled(testing)
                    .accessibilityIdentifier("saveQwenSettings")
            }
            if !status.isEmpty {
                Text(status).font(.system(size: 12)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("qwenConnectionStatus")
            }
            if !status.isEmpty || AISettings.shared.cleanupError != nil {
                Button("复制状态信息") {
                    let report = ["SeeSay AI · Build " + (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "未知"), status, AISettings.shared.cleanupError ?? ""].filter { !$0.isEmpty }.joined(separator: "\n")
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(report, forType: .string)
                }.font(.system(size: 11))
            }
            if let error = AISettings.shared.cleanupError {
                Text(error).font(.system(size: 11)).foregroundStyle(.red)
                Button("重新清理旧版密钥") { AISettings.shared.cleanupLegacyKeys() }
            } else {
                Text("旧版本应用的钥匙串密钥记录已清理。新版仅临时使用密钥。")
                    .font(.system(size: 10)).foregroundStyle(.secondary)
            }
            Text("连接测试、内容联想与智能修正会调用所选模型服务，按对应账户计费。")
                .font(.system(size: 10)).foregroundStyle(.secondary)
            HStack {
                Button("清空本机历史") { ConversationHistory.shared.clear() }
                Button("重置联想偏好") { QuestionPersonalization.shared.clear() }
            }.font(.system(size:11))
            HStack {
                Link("获取\(draft.provider.shortName) API Key", destination: draft.provider.keyHelpURL)
                Spacer()
                Button("清除本次密钥") {
                    do { try AISettings.shared.removeKey(for: draft); key = ""; hasKey = false; status = "\(draft.provider.shortName) 本次密钥已清空；退出 App 也会清空。" }
                    catch { status = error.localizedDescription }
                }.foregroundStyle(.secondary).disabled(testing)
            }.font(.system(size: 11))
        }
        .padding(26).frame(width: 570)
        .background(SeeSayTheme.surface)
        .onAppear { draft = AISettings.shared.configuration; status = ""; refreshKeyState() }
        .onChange(of: draft.baseURL) { old, new in
            if old != new { key = ""; status = "" }
            refreshKeyState()
        }
        .onDisappear { testTask?.cancel(); key = "" }
        .onReceive(NotificationCenter.default.publisher(for: .seeSaySleepRequested)) { _ in testTask?.cancel(); key = "" }
        }
        .frame(width: 570, height: min(740, max(460, (NSScreen.main?.visibleFrame.height ?? 800) - 100)))
        .background(SeeSayTheme.surface)
        .background(SettingsWindowSurface())
        .background(SeeSayAppearanceBridge(selection:appearance))
        .environment(\.colorScheme,AppAppearance.shared.scheme(appearance))
        .onChange(of:idleSeconds) { _, value in
            let normalized=IdleSleepPolicy.normalize(value)
            if normalized != value { idleSeconds=normalized }
            AppPresence.shared.rescheduleIdle()
        }
    }
    private func refreshKeyState() {
        hasKey = AISettings.shared.hasCredential(for: draft)
    }
    private func selectProvider(_ provider: AIServiceProvider) {
        guard provider != draft.provider, !testing else { return }
        serviceDrafts[draft.provider] = draft
        let enabled = draft.enabled
        var next = serviceDrafts[provider] ?? AIConfiguration()
        next.enabled = enabled
        if serviceDrafts[provider] == nil {
            next.baseURL = provider.defaultBaseURL
            next.model = provider.defaultModel
        }
        key = ""; status = ""
        draft = next
        refreshKeyState()
    }
    private func save() {
        do {
            try AISettings.shared.save(draft, newKey: key)
            key = ""; refreshKeyState()
            status = draft.enabled ? "已启用真实回答（\(draft.provider.shortName)）；密钥仅在本次运行中使用，退出即清空，不会保存。" : "偏好已更新，当前为离线预置演示；密钥不会持久保存。"
        } catch { status = error.localizedDescription }
    }
    private func testConnection() {
        let config = draft, supplied = key.trimmingCharacters(in: .whitespacesAndNewlines)
        let credential: String
        do {
            _ = try config.endpoint()
            credential = supplied.isEmpty ? try AISettings.shared.credential(for: config) : supplied
        } catch { status = error.localizedDescription; return }
        testing = true; status = "正在连接\(config.provider.shortName)…"
        testTask = Task { @MainActor in
            defer { testing = false }
            do {
                _ = try await QwenClient.stream(config: config, key: credential, history: [], content: [.text("请仅回复：连接成功")], test: true) { _ in }
                try Task.checkCancellation()
                status = "连接成功。选择「真实回答」并点击「本次使用」；密钥不会保存，退出后需重新填写。"
            } catch is CancellationError { status = "连接测试已取消。" }
            catch { status = error.localizedDescription + "\n连接测试仅发送文字，不含附件，使用非思考模式。\n模型：" + config.model }
        }
    }
}

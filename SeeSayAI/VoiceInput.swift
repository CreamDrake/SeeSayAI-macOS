import SwiftUI
import AVFoundation
import Speech
import Accelerate
import Observation

@Observable @MainActor final class VoiceInputController {
    static let shared = VoiceInputController()
    var transcript = ""
    private(set) var recording = false
    private(set) var preparing = false
    private(set) var captureFailed = false
    private(set) var status = "点击开始，然后说出你的问题"
    private let engine = AVAudioEngine()
    private var recognition: SFSpeechRecognitionTask?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var timer: Task<Void, Never>?
    private var generation = UUID()
    private var tapInstalled = false
    private var silenceTask: Task<Void, Never>?
    private var finalizationTask: Task<Void, Never>?
    private var finishing = false
    private var lastSpeechAt = Date()

    func start(locale: String) async {
        guard !recording, !preparing else { return }
        stop(); captureFailed = false
        let token = UUID(); generation = token; preparing = true; transcript = ""; status = "正在申请语音权限…"
        let authorization = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
        }
        guard generation == token else { return }
        guard authorization == .authorized else { preparing = false; status = "语音识别未获授权。可在系统设置 → 隐私与安全性 → 语音识别中允许 SeeSay AI；已有文字未改动。"; return }
        let microphone = await AVCaptureDevice.requestAccess(for: .audio)
        guard generation == token else { return }
        guard microphone else { preparing = false; status = "麦克风未获授权。可在系统设置 → 隐私与安全性 → 麦克风中允许 SeeSay AI；已有文字未改动。"; return }
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: locale)), recognizer.isAvailable else {
            preparing = false; status = "当前语言的系统语音识别暂不可用，请检查网络或改用文字。"; return
        }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.addsPunctuation = true
        request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
        self.request = request
        let input = engine.inputNode, format = engine.inputNode.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { preparing = false; self.request = nil; status = "未发现可用麦克风，请检查系统输入设备。"; return }
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            request.append(buffer)
            guard let channel = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return }
            var level: Float = 0
            vDSP_rmsqv(channel, 1, &level, vDSP_Length(buffer.frameLength))
            if level > 0.008 {
                Task { @MainActor [weak self] in
                    guard let self, self.generation == token else { return }
                    self.lastSpeechAt = Date()
                }
            }
        }
        tapInstalled = true
        recognition = recognizer.recognitionTask(with: request) { [weak self] result, error in
            let text = result?.bestTranscription.formattedString, final = result?.isFinal ?? false, failed = error != nil
            Task { @MainActor [weak self] in
                guard let self, self.generation == token else { return }
                if let text {
                    self.transcript = text
                    if !text.isEmpty && !final && !failed && !self.finishing { self.scheduleSilenceEnd(token) }
                }
                if final || failed {
                    self.captureFailed = failed
                    self.stop()
                    self.status = failed ? (self.transcript.isEmpty ? "未能识别语音，请检查麦克风或重试。" : "识别提前结束，已保留部分文字，请检查完整性。") : "识别已结束，可修改文字后填入。"
                }
            }
        }
        do {
            engine.prepare(); try engine.start()
            recording = true; preparing = false; lastSpeechAt = Date()
            silenceTask = Task { @MainActor [weak self] in
                do { try await Task.sleep(for: .seconds(9)) } catch { return }
                guard let self, self.generation == token, self.transcript.isEmpty else { return }
                self.captureFailed = true; self.stop(); self.status = "未识别到说话，请检查麦克风后重试。"
            }
            status = request.requiresOnDeviceRecognition ? "正在本机识别 · 最长 45 秒" : "正在使用 Apple 语音识别 · 最长 45 秒"
            timer = Task { @MainActor [weak self] in
                do { try await Task.sleep(for: .seconds(45)) } catch { return }
                guard let self, self.generation == token else { return }
                self.finishRecognition()
            }
        } catch { stop(); status = "麦克风启动失败，请检查系统输入设备后重试。" }
    }
    private func scheduleSilenceEnd(_ token: UUID) {
        silenceTask?.cancel()
        silenceTask = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .milliseconds(1400)) } catch { return }
            guard let self, self.generation == token, self.recording else { return }
            if Date().timeIntervalSince(self.lastSpeechAt) < 1.4 { self.scheduleSilenceEnd(token); return }
            self.finishRecognition()
        }
    }
    func finishRecognition() {
        guard recording, !finishing else { return }
        finishing = true; preparing = true; silenceTask?.cancel(); silenceTask = nil; timer?.cancel()
        engine.stop()
        if tapInstalled { engine.inputNode.removeTap(onBus: 0); tapInstalled = false }
        request?.endAudio()
        status = "正在完成最后一句转写…"
        let current = generation
        finalizationTask = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .milliseconds(900)) } catch { return }
            guard let self, self.generation == current else { return }
            self.stop(); self.status = "转写已完成，正在自动修正…"
        }
    }
    func stop() {
        silenceTask?.cancel(); silenceTask = nil; finalizationTask?.cancel(); finalizationTask = nil
        generation = UUID(); timer?.cancel(); timer = nil
        engine.stop()
        if tapInstalled { engine.inputNode.removeTap(onBus: 0); tapInstalled = false }
        if !finishing { request?.endAudio() }; request = nil; finishing = false
        recognition?.cancel(); recognition = nil
        recording = false; preparing = false
    }
    func reset() { stop(); transcript = ""; status = "点击开始，然后说出你的问题" }
}

struct VoiceInputView: View {
    @Environment(\.colorScheme) private var scheme
    var onTranscribed:((String)->Void)? = nil
    @State private var correctionPreview=""
    @State private var insertedOriginal:String?
    @State private var voice = VoiceInputController.shared
    @State private var aiSettings = AISettings.shared
    @State private var cleaning = false
    @State private var status = ""
    @State private var task: Task<Void, Never>?
    @State private var token = UUID()
    @State private var visible = false
    let onInsert: (String, String) -> Void
    let onClose: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Label(cleaning ? "正在智能修正" : "智能语音输入", systemImage: "waveform")
                    .font(.system(size: 14, weight: .semibold))
                Spacer()
                if voice.recording || voice.preparing || cleaning { ProgressView().controlSize(.small) }
            }
            Text(status.isEmpty ? voice.status : status).font(.system(size: 11)).foregroundStyle(SeeSayTheme.readableMuted(scheme))
                .fixedSize(horizontal: false, vertical: true)
            if !voice.transcript.isEmpty {
                ScrollView { Text(voice.transcript).font(.system(size: 13)).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled) }
                    .frame(maxHeight: 115).padding(10).background(SeeSayTheme.surface, in: RoundedRectangle(cornerRadius: 10))
            }
            if cleaning,!correctionPreview.isEmpty {
                Text(correctionPreview).font(.system(size:13)).foregroundStyle(SeeSayTheme.readableInk(scheme))
                    .frame(maxHeight:96,alignment:.top).clipped().accessibilityLabel("智能整理预览")
            }
            HStack {
                if voice.recording || voice.preparing {
                    Button("结束并修正") { voice.finishRecognition() }.disabled(voice.preparing)
                } else if !cleaning {
                    Button("重新录入") { start() }
                    if !voice.transcript.isEmpty { Button("重新智能修正") { cleanup() } }
                }
                Spacer()
                Button("取消") { token = UUID(); task?.cancel(); voice.reset(); onClose() }
            }
            if !aiSettings.hasCredential(for: aiSettings.configuration) {
                SettingsLink { Text("填写本次 API Key") }
            }
            Text("结束说话后自动进行智能修正并填入输入框，不会自动发送问题。数字、人名及原意请自行核对。")
                .font(.system(size: 10)).foregroundStyle(SeeSayTheme.readableMuted(scheme)).fixedSize(horizontal: false, vertical: true)
            Text("系统优先本机转写，不支持时可能使用 Apple 识别服务。密钥仅本次运行临时使用。")
                .font(.system(size: 10)).foregroundStyle(SeeSayTheme.readableMuted(scheme)).fixedSize(horizontal: false, vertical: true)
        }.padding(18).frame(width:365)
            .foregroundStyle(SeeSayTheme.readableInk(scheme))
            .background(SeeSayTheme.popoverSurface(scheme))
            .tint(SeeSayTheme.readableInk(scheme))
            .onAppear { visible = true; voice.reset(); start() }
            .onDisappear { visible = false; token = UUID(); task?.cancel(); cleaning = false; voice.stop(); AppPresence.shared.setBusy("voice", false) }
            .onChange(of: voice.recording) { old, new in
                if old && !new && visible && !cleaning && !voice.captureFailed && !voice.transcript.isEmpty {
                    cleanup()
                }
            }
            .onChange(of: [voice.recording, voice.preparing, cleaning]) { _, _ in
                AppPresence.shared.setBusy("voice", voice.recording || voice.preparing || cleaning)
            }
    }
    private func start() {
        guard aiSettings.hasCredential(for: aiSettings.configuration) else { status = "请先填写本次运行的模型服务 API Key，语音会自动进行 AI 修正。"; return }
        status = "";correctionPreview="";insertedOriginal=nil; token = UUID(); task?.cancel()
        task = Task { await voice.start(locale: "zh-CN") }
    }
    private func cleanup() {
        let original = voice.transcript, config = aiSettings.configuration
        let key: String
        do { key = try aiSettings.credential(for: config) }
        catch { status = error.localizedDescription; return }
        guard original.count <= 6000 else { status = "语音超过 6000 字，请缩短后重试。"; return }
        if insertedOriginal != original { onTranscribed?(original);insertedOriginal=original }
        let current = UUID(); token = current; cleaning = true;correctionPreview="";status="原始转写已填入，正在智能整理；可先使用或编辑原文。"
        task = Task { @MainActor in
            defer { if token == current { cleaning = false } }
            do {
                let corrected = try await QwenClient.stream(config: config, key: key, history: [], content: [.text(original)], purpose: .voiceCleanup) { text in
                    guard visible,token==current else { return };correctionPreview=text
                }
                try Task.checkCancellation()
                guard visible, token == current else { return }
                onInsert(corrected, original); voice.reset(); onClose()
            } catch is CancellationError { return }
            catch { if token == current { status = error.localizedDescription + " 原始转写仍保留，请重试。" } }
        }
    }
}

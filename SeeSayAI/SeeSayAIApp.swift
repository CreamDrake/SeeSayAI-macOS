import SwiftUI
import AppKit
import Carbon

extension Notification.Name {
    static let seeSayDemoSceneRequested = Notification.Name("SeeSayAI.DemoScene")
    static let seeSayResetRequested = Notification.Name("SeeSayAI.Reset")
    static let seeSayCaptureRequested = Notification.Name("SeeSayAI.RequestScreenCapture")
    static let seeSayVoiceRequested=Notification.Name("SeeSayAI.Voice")
    static let seeSayHistoryRequested=Notification.Name("SeeSayAI.History")
    static let seeSayCollapseRequested=Notification.Name("SeeSayAI.Collapse")
    static let seeSaySettingsRequested = Notification.Name("SeeSayAI.Settings")
}

final class SeeSayHotKeyDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    // SEESAY_AGENT_UI_FIX_V03: Agent control belongs in the macOS status item menu.
    private let agentModeKey = "SeeSayAI.ExperimentalAgentModeEnabled"
    private weak var agentModeMenuItem: NSMenuItem?
    private var eventMonitor: Any?
    private var statusItem: NSStatusItem?
    func applicationDidFinishLaunching(_ notification: Notification) {
        ShortcutManager.shared.start { action in
            if action == .wake { AppPresence.shared.toggle();return }
            AppPresence.shared.wake()
            let name:Notification.Name
            switch action {
            case .capture:name = .seeSayCaptureRequested
            case .voice:name = .seeSayVoiceRequested
            case .history:name = .seeSayHistoryRequested
            case .newConversation:name = .seeSayResetRequested
            case .collapse:name = .seeSayCollapseRequested
            case .settings:name = .seeSaySettingsRequested
            case .wake:return
            }
            NotificationCenter.default.post(name:name,object:nil)
        }
        eventMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown,.leftMouseDown,.rightMouseDown,.scrollWheel]) { event in
            DispatchQueue.main.async { AppPresence.shared.activity() }
            return event
        }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "waveform.circle", accessibilityDescription: "SeeSay AI")
        let menu = NSMenu()
        for (title, selector) in [("唤醒／休眠 · ⌃⌥Space", #selector(toggle)), ("区域／窗口截图 · ⌃⌥S", #selector(capture)), ("AI 设置", #selector(settings))] {
            let entry = NSMenuItem(title: title, action: selector, keyEquivalent: ""); entry.target = self; menu.addItem(entry)
        }
        menu.addItem(.separator())
        let agentItem = NSMenuItem(title: "实验性多 Agent（含附件）", action: /* SEESAY_FLOW25_CONTEXT_V01 */ #selector(toggleAgentMode), keyEquivalent: "")
        agentItem.target = self
        agentItem.state = UserDefaults.standard.bool(forKey: agentModeKey) ? .on : .off
        menu.addItem(agentItem)
        agentModeMenuItem = agentItem
        menu.delegate = self
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "退出 SeeSay AI", action: #selector(quitApp), keyEquivalent: "q"); quit.target = self; menu.addItem(quit)
        item.menu = menu; statusItem = item
        if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"), let image = NSImage(contentsOf: url) { NSApp.applicationIconImage = image }
    }
    func menuWillOpen(_ menu: NSMenu) {
        menu.items.first(where:{$0.action == #selector(toggle)})?.title="唤醒／休眠 · "+ShortcutManager.shared.label(.wake)
        menu.items.first(where:{$0.action == #selector(capture)})?.title="区域／窗口截图 · "+ShortcutManager.shared.label(.capture)
        agentModeMenuItem?.state = UserDefaults.standard.bool(forKey: agentModeKey) ? .on : .off
    }
    @objc private func toggleAgentMode() {
        let next = !UserDefaults.standard.bool(forKey: agentModeKey)
        UserDefaults.standard.set(next, forKey: agentModeKey)
        agentModeMenuItem?.state = next ? .on : .off
    }
    @objc private func toggle() { AppPresence.shared.toggle() }
    @objc private func capture() { AppPresence.shared.wake(); NotificationCenter.default.post(name: .seeSayCaptureRequested, object: nil) }
    @objc private func settings() { AppPresence.shared.wake(); NotificationCenter.default.post(name: .seeSaySettingsRequested, object: nil) }
    @objc private func quitApp() { NSApp.terminate(nil) }
    func applicationDidHide(_ notification: Notification) { AppPresence.shared.sleep() }
    func applicationDidUnhide(_ notification: Notification) { AppPresence.shared.wake() }
    func applicationDidBecomeActive(_ notification: Notification) { AppPresence.shared.setUserActive(true) }
    func applicationDidResignActive(_ notification: Notification) { AppPresence.shared.setUserActive(false) }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool { AppPresence.shared.wake(); return true }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationWillTerminate(_ notification: Notification) {
        AppPresence.shared.sleep(); FloatingWindowDrag.shared.shutdown(); AISettings.shared.clearSession()
        VoiceInputController.shared.stop(); FileThumbnailService.shared.cancelAll(); ScreenshotSession.cleanup()
        ShortcutManager.shared.shutdown()
        if let eventMonitor { NSEvent.removeMonitor(eventMonitor) }
        if let statusItem { NSStatusBar.system.removeStatusItem(statusItem) }
    }
}

@main struct SeeSayAIApp: App {
    @AppStorage("SeeSayAI.ExperimentalAgentModeEnabled") private var experimentalAgentModeEnabled = false
    @NSApplicationDelegateAdaptor(SeeSayHotKeyDelegate.self) private var appDelegate
    var body: some Scene {
        Window("SeeSay AI", id: "main") { ContentView() }
            .defaultSize(width: 570, height: 196)
            .windowStyle(.hiddenTitleBar).windowResizability(.contentSize)
            
            .commands {
                CommandGroup(replacing: .newItem) {
                    Button("新对话") { NotificationCenter.default.post(name: .seeSayResetRequested, object: nil) }.keyboardShortcut("n", modifiers: .command)
                }
                CommandMenu("悬浮窗") {
                    Button("唤醒／休眠 · "+ShortcutManager.shared.label(.wake)) { AppPresence.shared.toggle() }
                    Button("区域／窗口截图 · "+ShortcutManager.shared.label(.capture)) { AppPresence.shared.wake(); NotificationCenter.default.post(name: .seeSayCaptureRequested, object: nil) }
                }
                CommandMenu("Agent") {
                    Toggle("实验性多 Agent（新对话含附件）", isOn: $experimentalAgentModeEnabled)
                }
                CommandMenu("演示") {
                    ForEach(DemoScene.allCases) { scene in
                        Button(scene.title) { AppPresence.shared.wake(); NotificationCenter.default.post(name: .seeSayDemoSceneRequested, object: scene.rawValue) }
                    }
                }
            }
        Settings { AISettingsView() }
    }
}

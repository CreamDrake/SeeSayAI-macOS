// SEESAY_RESUMABLE_STREAM_V04
// SEESAY_PERFORMANCE_LOCAL_SELECTION_03
import AppKit
import SwiftUI
import Observation
import QuartzCore

extension Notification.Name {
    static let seeSaySleepRequested = Notification.Name("SeeSayAI.Sleep")
    static let seeSayWakeRequested = Notification.Name("SeeSayAI.Wake")
    static let seeSayDisplaySettled = Notification.Name("SeeSayAI.DisplaySettled")
}

@Observable @MainActor final class AppPresence: NSObject, NSWindowDelegate {
    static let shared = AppPresence()
    private(set) var awake = true
    private(set) var shortcutStatus = ""
    private weak var mainWindow: NSWindow?
    var captureMainWindow: NSWindow? { mainWindow }
    private weak var previousDelegate: NSWindowDelegate?
    private var idleTask: Task<Void, Never>?
    private var busy: Set<String> = []
    private var lastActivity = Date()
    private var captureOrb: NSPanel?
    func register(_ window: NSWindow) {
        mainWindow = window
        if window.delegate !== self { previousDelegate = window.delegate; window.delegate = self }
        window.isRestorable = false
        window.isMovable = true; window.isMovableByWindowBackground = false
        FloatingWindowDrag.shared.register(window)
        window.isOpaque = false; window.backgroundColor = .clear; window.hasShadow = false
        window.ignoresMouseEvents = false
        window.invalidateShadow()
        window.level = .floating
        window.titleVisibility = .hidden; window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        for type in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] { window.standardWindowButton(type)?.isHidden = true }
        if !awake { window.orderOut(nil) } else { scheduleIdle() }
    }

    func beginCapturePresentation() {
        guard awake, captureOrb == nil,
              let mainWindow else { return }

        let pointer = NSEvent.mouseLocation
        let screen = NSScreen.screens.first {
            $0.frame.contains(pointer)
        } ?? mainWindow.screen ?? NSScreen.main
        guard let screen else { return }

        let side: CGFloat = 52
        let area = screen.visibleFrame
        let destination = NSRect(
            x: area.maxX - side - 12,
            y: max(
                area.minY + 12,
                min(pointer.y - side / 2,
                    area.maxY - side - 12)
            ),
            width: side,
            height: side
        )

        let initial = NSRect(
            x: mainWindow.frame.midX - 36,
            y: mainWindow.frame.midY - 36,
            width: 72,
            height: 72
        )

        let orb = NSPanel(
            contentRect: initial,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        orb.isOpaque = false
        orb.backgroundColor = .clear
        orb.hasShadow = true
        orb.isReleasedWhenClosed = false
        orb.ignoresMouseEvents = true
        orb.level = NSWindow.Level(
            rawValue: NSWindow.Level.popUpMenu.rawValue + 2
        )
        orb.collectionBehavior = [
            .canJoinAllSpaces, .fullScreenAuxiliary
        ]
        orb.contentView = NSHostingView(
            rootView: CaptureOrbView()
        )

        captureOrb = orb
        orb.orderFrontRegardless()

        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.24
            context.timingFunction = CAMediaTimingFunction(
                name: .easeInEaseOut
            )
            orb.animator().setFrame(destination, display: true)
            mainWindow.animator().alphaValue = 0
        } completionHandler: { [weak self, orbID = ObjectIdentifier(orb)] in
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }

                guard self.captureOrb.map(ObjectIdentifier.init) == orbID
                else { return }

                self.mainWindow?.orderOut(nil)
                self.mainWindow?.alphaValue = 1
            }
        }
    }

    func hideCaptureOrbForFrame() {
        captureOrb?.orderOut(nil)
    }

    func showCaptureOrbAfterFrame() {
        if awake {
            captureOrb?.orderFrontRegardless()
        }
    }

    func endCapturePresentation() {
        guard let orb = captureOrb else { return }
        captureOrb = nil
        orb.orderOut(nil)
        orb.close()

        guard awake, let mainWindow else { return }
        mainWindow.alphaValue = 0
        mainWindow.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)

        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.23
            mainWindow.animator().alphaValue = 1
        }
    }

    // Avoid synchronous repositioning during SwiftUI resizing.
    func windowDidResize(_ notification: Notification) {}

    func finishWindowDrag() {
        guard awake, captureOrb == nil else { return }

        NotificationCenter.default.post(
            name: .seeSayDisplaySettled,
            object: nil
        )

        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(180))
            self?.constrainWindowAfterDrag()
        }
    }

    private func constrainWindowAfterDrag() {
        guard awake, let window = mainWindow else { return }
        let frame = window.frame

        guard let screen = NSScreen.screens.max(by: {
            let a = $0.visibleFrame.intersection(frame)
            let b = $1.visibleFrame.intersection(frame)
            return a.width * a.height < b.width * b.height
        }) else { return }

        let area = screen.visibleFrame.insetBy(dx: 12, dy: 12)

        let x = min(
            max(frame.minX, area.minX),
            max(area.minX, area.maxX - frame.width)
        )
        let y = min(
            max(frame.minY, area.minY),
            max(area.minY, area.maxY - frame.height)
        )

        if abs(x - frame.minX) > 2 ||
           abs(y - frame.minY) > 2 {
            window.setFrameOrigin(NSPoint(x: x, y: y))
        }
    }

    func shortcutRegistrationFailed() { shortcutStatus = "快捷键注册失败，可从 Dock 或菜单栏唤醒。" }
    func setUserActive(_ active: Bool) { if active { activity() } else { scheduleIdle() } }
    func activity() { if awake { lastActivity=Date();scheduleIdle() } }
    func setBusy(_ reason: String, _ value: Bool) {
        if value { busy.insert(reason) } else { busy.remove(reason);lastActivity=Date() }
        scheduleIdle()
    }
    func rescheduleIdle() { scheduleIdle() }
    private func scheduleIdle() {
        idleTask?.cancel();idleTask=nil
        let stored=UserDefaults.standard.object(forKey:IdleSleepPolicy.key) as? Double ?? 45
        guard awake,let delay=IdleSleepPolicy.delay(timeout:stored,idleFor:Date().timeIntervalSince(lastActivity),busy:!busy.isEmpty) else { return }
        idleTask=Task { @MainActor [weak self] in
            do { try await Task.sleep(for:.seconds(delay)) } catch { return }
            guard let self,self.awake,self.busy.isEmpty else { return }
            self.sleep()
        }
    }
    func sleep() {
        guard awake else { return }
        awake = false; idleTask?.cancel(); idleTask = nil
        FloatingWindowDrag.shared.cancel()
        if let orb = captureOrb {
            orb.orderOut(nil)
            orb.close()
            captureOrb = nil
        }
        NotificationCenter.default.post(name: .seeSaySleepRequested, object: nil)
        busy.removeAll()
        mainWindow?.orderOut(nil)
    }
    func wake() {
        let wasSleeping = !awake
        awake = true
        if mainWindow == nil {
            mainWindow = NSApp.windows.first(where: {
                $0.title == "SeeSay AI" && !($0 is NSPanel)
            })
        }

        if captureOrb == nil {
            mainWindow?.alphaValue = 1
        }
        mainWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        if wasSleeping { NotificationCenter.default.post(name: .seeSayWakeRequested, object: nil) }
        lastActivity=Date();scheduleIdle()
    }
    func toggle() { awake ? sleep() : wake() }
    func windowShouldClose(_ sender: NSWindow) -> Bool { sleep(); return false }
    override func responds(to selector: Selector!) -> Bool { super.responds(to: selector) || previousDelegate?.responds(to: selector) == true }
    override func forwardingTarget(for selector: Selector!) -> Any? {
        if previousDelegate?.responds(to: selector) == true { return previousDelegate }
        return super.forwardingTarget(for: selector)
    }
}

struct SettingsWindowSurface: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { Surface() }
    func updateNSView(_ nsView: NSView, context: Context) {}
    private final class Surface: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            window?.level = .floating
            window?.isRestorable = false
            window?.isMovable = true; window?.isMovableByWindowBackground = false
            if let window { FloatingWindowDrag.shared.register(window); window.hasShadow = true; window.invalidateShadow() }
        }
    }
}


private struct CaptureOrbView: View {
    var body: some View {
        ZStack {
            Circle().fill(
                LinearGradient(
                    colors: [
                        Color(
                            red: 0.94,
                            green: 0.99,
                            blue: 0.97
                        ),
                        Color(
                            red: 0.48,
                            green: 0.81,
                            blue: 0.71
                        )
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            Circle().strokeBorder(
                .white.opacity(0.86),
                lineWidth: 1.5
            )
            Image(systemName: "viewfinder")
                .font(.system(size: 21, weight: .medium))
                .foregroundStyle(
                    Color(
                        red: 0.12,
                        green: 0.40,
                        blue: 0.32
                    )
                )
        }
        .padding(2)
        .accessibilityLabel("SeeSay 正在截图")
    }
}

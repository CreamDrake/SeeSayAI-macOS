// SEESAY_RESUMABLE_STREAM_V04
import AppKit
import ScreenCaptureKit
import ApplicationServices

enum CaptureFailure: LocalizedError {
    case permission, emptyImage, alreadyCapturing
    var errorDescription: String? {
        switch self {
        case .permission: return "屏幕录制权限尚未可用。请在系统设置 → 隐私与安全性 → 屏幕与系统音频录制中允许 SeeSay AI Studio。如果系统要求重启，请注意当前会话尚未保存。"
        case .emptyImage: return "未能生成截图，请重新选择区域。已有附件仍然保留。"
        case .alreadyCapturing: return "正在进行截图，请先完成或取消当前选区。"
        }
    }
}

@MainActor
enum CaptureDiagnostics {
    static let url = FileManager.default.temporaryDirectory.appendingPathComponent("SeeSayAI-capture.log")
    static func record(_ stage: String) {
        let line = "\(Date().ISO8601Format()) \(stage)\n"
        guard let data = line.data(using: .utf8) else { return }
        if let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
           let size = attributes[.size] as? NSNumber, size.intValue > 65_536 { try? data.write(to: url); return }
        if !FileManager.default.fileExists(atPath: url.path) { try? data.write(to: url); return }
        if let file = try? FileHandle(forWritingTo: url) {
            defer { try? file.close() }
            _ = try? file.seekToEnd(); try? file.write(contentsOf: data)
        }
    }
}

private enum CaptureTarget {
    case region(CGRect)
    case window(SCWindow)
}

@MainActor
final class ScreenshotSelector {
    static let shared = ScreenshotSelector()
    private(set) var isCapturing = false
    private var overlays: [NSPanel] = []
    private var continuation: CheckedContinuation<CaptureTarget?, Never>?
    private var cursorPushed = false
    private var cancelledForSleep = false

    func capture() async throws -> NSImage? {
        guard !isCapturing else { throw CaptureFailure.alreadyCapturing }
        isCapturing = true; cancelledForSleep = false
        var appWindows: [NSWindow] = []
        CaptureDiagnostics.record("begin")
        defer {
            // Keep the lifecycle guard active until the main window is visible again.
            if AppPresence.shared.awake && !cancelledForSleep {
                appWindows.forEach { $0.makeKeyAndOrderFront(nil) }
                if !appWindows.isEmpty { NSApp.activate(ignoringOtherApps: true) }
            }
            isCapturing = false
            CaptureDiagnostics.record("restored")
        }
        guard CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() else {
            CaptureDiagnostics.record("permission-unavailable")
            throw CaptureFailure.permission
        }
        CaptureDiagnostics.record("permission-ready")
        let windows = await selectableWindows()
        guard AppPresence.shared.awake && !cancelledForSleep else { return nil }
        appWindows = NSApp.windows.filter { $0.isVisible && $0.identifier?.rawValue == "main" }
        if appWindows.isEmpty { appWindows = NSApp.windows.filter { $0.isVisible && $0.level == .floating && !($0 is NSPanel) } }
        appWindows.forEach { $0.orderOut(nil) }
        guard let target = await selectTarget(windows: windows) else {
            CaptureDiagnostics.record("cancelled"); return nil
        }
        AppPresence.shared.hideCaptureOrbForFrame()
        try await Task.sleep(for: .milliseconds(160))
        guard AppPresence.shared.awake && !cancelledForSleep else { return nil }
        let cgImage: CGImage
        switch target {
        case .region(let rect):
            CaptureDiagnostics.record("capture-region \(Int(rect.width))x\(Int(rect.height))")
            cgImage = try await captureRegion(rect)
        case .window(let window):
            CaptureDiagnostics.record("capture-window")
            let filter = SCContentFilter(desktopIndependentWindow: window)
            let configuration = SCStreamConfiguration()
            let scale = CGFloat(filter.pointPixelScale)
            configuration.width = max(1, Int(filter.contentRect.width * scale))
            configuration.height = max(1, Int(filter.contentRect.height * scale))
            configuration.ignoreShadowsSingleWindow = true
            configuration.showsCursor = false
            cgImage = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
        }
        guard !cancelledForSleep else { return nil }
        CaptureDiagnostics.record("image-ready \(cgImage.width)x\(cgImage.height)")
        return NSImage(cgImage: cgImage, size: .zero)
    }

    /// Continuous capture: Escape/right-click ends the whole session.
    func captureContinuous(onImage: @MainActor (NSImage) throws -> Bool) async throws {
        guard !isCapturing else { throw CaptureFailure.alreadyCapturing }
        isCapturing = true
        cancelledForSleep = false
        var appWindows: [NSWindow] = []
        CaptureDiagnostics.record("continuous-begin")

        defer {
            if AppPresence.shared.awake && !cancelledForSleep {
                appWindows.forEach { $0.makeKeyAndOrderFront(nil) }
                if !appWindows.isEmpty {
                    NSApp.activate(ignoringOtherApps: true)
                }
            }
            isCapturing = false
            CaptureDiagnostics.record("continuous-ended")
        }

        guard CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() else {
            throw CaptureFailure.permission
        }

        let windows = await selectableWindows()
        guard AppPresence.shared.awake && !cancelledForSleep else { return }

        appWindows = NSApp.windows.filter {
            $0.isVisible && $0.identifier?.rawValue == "main"
        }
        if appWindows.isEmpty {
            appWindows = NSApp.windows.filter {
                $0.isVisible && $0.level == .floating && !($0 is NSPanel)
            }
        }
        appWindows.forEach { $0.orderOut(nil) }

        while AppPresence.shared.awake && !cancelledForSleep && !Task.isCancelled {
            guard let target = await selectTarget(windows: windows) else { break }

            // The selection panels have been removed before capturing.
            AppPresence.shared.hideCaptureOrbForFrame()
            try await Task.sleep(for: .milliseconds(160))
            guard AppPresence.shared.awake && !cancelledForSleep && !Task.isCancelled else { break }

            let cgImage: CGImage
            switch target {
            case .region(let rect):
                CaptureDiagnostics.record("continuous-region \(Int(rect.width))x\(Int(rect.height))")
                cgImage = try await captureRegion(rect)

            case .window(let window):
                CaptureDiagnostics.record("continuous-window")
                let filter = SCContentFilter(desktopIndependentWindow: window)
                let configuration = SCStreamConfiguration()
                let scale = CGFloat(filter.pointPixelScale)
                configuration.width = max(1, Int(filter.contentRect.width * scale))
                configuration.height = max(1, Int(filter.contentRect.height * scale))
                configuration.ignoreShadowsSingleWindow = true
                configuration.showsCursor = false
                cgImage = try await SCScreenshotManager.captureImage(
                    contentFilter: filter,
                    configuration: configuration
                )
            }

            guard AppPresence.shared.awake && !cancelledForSleep && !Task.isCancelled else { break }
            CaptureDiagnostics.record("continuous-image-ready \(cgImage.width)x\(cgImage.height)")

            let shouldContinue = try onImage(
                NSImage(cgImage: cgImage, size: .zero)
            )
            AppPresence.shared.showCaptureOrbAfterFrame()
            if !shouldContinue { break }
        }
    }

    func captureQuickRegion(
        _ rect: CGRect
    ) async throws -> NSImage {
        guard CGPreflightScreenCaptureAccess()
            || CGRequestScreenCaptureAccess() else {
            throw CaptureFailure.permission
        }

        try await Task.sleep(for: .milliseconds(260))
        AppPresence.shared.hideCaptureOrbForFrame()
        try await Task.sleep(for: .milliseconds(120))

        let image = try await captureRegion(rect)
        return NSImage(cgImage: image, size: .zero)
    }

    // macOS 14 compatibility for region screenshots.
    private func captureRegion(_ rect: CGRect) async throws -> CGImage {
        if #available(macOS 15.2, *) {
            return try await SCScreenshotManager.captureImage(in: rect)
        }

        let content = try await SCShareableContent.excludingDesktopWindows(
            false,
            onScreenWindowsOnly: true
        )

        // The fallback handles a region contained within one display.
        guard let display = content.displays.first(where: {
            $0.frame.contains(rect)
        }) else {
            throw NSError(
                domain: "SeeSayAI.Capture",
                code: 1401,
                userInfo: [
                    NSLocalizedDescriptionKey:
                        "macOS 14 当前不支持跨显示器的单个选区，请分别框选各显示器内容。"
                ]
            )
        }

        let filter = SCContentFilter(
            display: display,
            excludingWindows: []
        )

        let configuration = SCStreamConfiguration()

        configuration.sourceRect = CGRect(
            x: rect.minX - display.frame.minX,
            y: rect.minY - display.frame.minY,
            width: rect.width,
            height: rect.height
        )

        let scale = CGFloat(display.width) / max(display.frame.width, 1)

        configuration.width = max(
            1, Int((rect.width * scale).rounded())
        )
        configuration.height = max(
            1, Int((rect.height * scale).rounded())
        )
        configuration.showsCursor = false

        return try await SCScreenshotManager.captureImage(
            contentFilter: filter,
            configuration: configuration
        )
    }

    private func selectableWindows() async -> [SCWindow] {
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
            let ownPID = ProcessInfo.processInfo.processIdentifier
            let windows = content.windows.filter {
                $0.owningApplication?.processID != ownPID && $0.frame.width >= 40 && $0.frame.height >= 40
            }
            let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
            let ids = info.filter { ($0[kCGWindowLayer as String] as? NSNumber)?.intValue == 0 }
                .compactMap { ($0[kCGWindowNumber as String] as? NSNumber)?.uint32Value }
            let ordered = ids.compactMap { id in windows.first { $0.windowID == id } }
            CaptureDiagnostics.record("window-candidates \(ordered.count)")
            return ordered
        } catch {
            CaptureDiagnostics.record("window-list-failed \((error as NSError).domain):\((error as NSError).code)")
            return [] // Free region selection remains usable if window enumeration fails.
        }
    }

    private func selectTarget(windows: [SCWindow]) async -> CaptureTarget? {
        await withCheckedContinuation { continuation in
            self.continuation = continuation
            let screens = NSScreen.screens
            let primaryTop = screens.first?.frame.maxY ?? 0
            var pointerPanel: NSPanel?
            for screen in screens {
                let panel = SelectionPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
                panel.setFrame(screen.frame, display: false)
                panel.level = .popUpMenu
                panel.isOpaque = false; panel.backgroundColor = .clear
                panel.hasShadow = false; panel.isReleasedWhenClosed = false
                panel.acceptsMouseMovedEvents = true
                panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
                let view = SelectionView(frame: NSRect(origin: .zero, size: screen.frame.size), windows: windows, primaryTop: primaryTop)
                view.onFinish = { [weak self] target in self?.finish(target) }
                panel.contentView = view
                overlays.append(panel)
                panel.orderFrontRegardless()
                if screen.frame.contains(NSEvent.mouseLocation) { pointerPanel = panel }
            }
            if let panel = pointerPanel ?? overlays.first {
                panel.makeKeyAndOrderFront(nil)
                panel.makeFirstResponder(panel.contentView)
                NSCursor.crosshair.push(); cursorPushed = true
                CaptureDiagnostics.record("selector-visible screens=\(screens.count)")
            } else { finish(nil) }
        }
    }

    func cancelForSleep() { cancelledForSleep = true; finish(nil) }

    private func finish(_ target: CaptureTarget?) {
        guard let pending = continuation else { return }
        continuation = nil // Mouse-up and Esc cannot complete the same session twice.
        // Never close and release a window while it is still dispatching mouseUp/keyDown.
        DispatchQueue.main.async { [self] in
            let panels = overlays
            overlays.removeAll()
            panels.forEach { $0.orderOut(nil); $0.close() }
            if cursorPushed { NSCursor.pop(); cursorPushed = false }
            CaptureDiagnostics.record(target == nil ? "selector-cancelled" : "selector-selected")
            pending.resume(returning: target)
        }
    }
}

private final class SelectionPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

private final class SelectionView: NSView {
    var onFinish: ((CaptureTarget?) -> Void)?
    private let candidates: [SCWindow]
    private let primaryTop: CGFloat
    private var start: NSPoint?
    private var selection = NSRect.zero
    private var hovered: SCWindow?
    private var windowMode = false
    private var tracking: NSTrackingArea?
    override var acceptsFirstResponder: Bool { true }
    override var isOpaque: Bool { false }

    init(frame: NSRect, windows: [SCWindow], primaryTop: CGFloat) {
        self.candidates = windows; self.primaryTop = primaryTop
        super.init(frame: frame)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
    override func updateTrackingAreas() {
        if let tracking { removeTrackingArea(tracking) }
        let next = NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect], owner: self)
        tracking = next; addTrackingArea(next); super.updateTrackingAreas()
    }
    override func resetCursorRects() { addCursorRect(bounds, cursor: windowMode ? .pointingHand : .crosshair) }
    private func updateHover(_ local: NSPoint) {
        guard let window else { return }
        let point = window.convertPoint(toScreen: local)
        let quartz = CGPoint(x: point.x, y: primaryTop - point.y)
        let next = candidates.first { $0.frame.contains(quartz) }
        if hovered?.windowID != next?.windowID { hovered = next; needsDisplay = true }
    }
    override func mouseMoved(with event: NSEvent) { updateHover(convert(event.locationInWindow, from: nil)) }
    override func mouseDown(with event: NSEvent) {
        start = convert(event.locationInWindow, from: nil); selection = .zero
        updateHover(start!); needsDisplay = true
    }
    override func mouseDragged(with event: NSEvent) {
        guard let start else { return }
        let point = convert(event.locationInWindow, from: nil)
        selection = CaptureGeometry.dragRect(from: start, to: point, within: bounds)
        needsDisplay = true
    }
    override func mouseUp(with event: NSEvent) {
        // Ignore the mouse-up that opened the selector; a selection must begin here.
        guard start != nil else { return }
        mouseDragged(with: event)
        if windowMode || (selection.width < 4 && selection.height < 4) {
            if let hovered { onFinish?(.window(hovered)) }
            else { start = nil; needsDisplay = true }
        } else if selection.width >= 4 && selection.height >= 4, let window {
            let screenRect = window.convertToScreen(selection)
            onFinish?(.region(CaptureGeometry.quartzRect(from: screenRect, primaryTop: primaryTop)))
        } else { start = nil; selection = .zero; needsDisplay = true }
    }
    override func rightMouseDown(with event: NSEvent) { onFinish?(nil) }
    override func cancelOperation(_ sender: Any?) { onFinish?(nil) }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { onFinish?(nil) }
        else if event.keyCode == 49 && start == nil {
            windowMode.toggle(); window?.invalidateCursorRects(for: self)
            updateHover(convert(window?.convertPoint(fromScreen: NSEvent.mouseLocation) ?? .zero, from: nil))
            needsDisplay = true
        } else { super.keyDown(with: event) }
    }
    override func draw(_ dirtyRect: NSRect) {
        NSGraphicsContext.current?.cgContext.clear(bounds)
        NSColor.black.withAlphaComponent(0.13).setFill(); bounds.fill()
        var highlight = selection
        if (start == nil || windowMode), let hovered, let window {
            let appKit = CaptureGeometry.appKitRect(from: hovered.frame, primaryTop: primaryTop)
            highlight = window.convertFromScreen(appKit).intersection(bounds)
        }
        if !highlight.isEmpty {
            NSGraphicsContext.current?.cgContext.clear(highlight)
            NSColor.systemMint.withAlphaComponent(0.13).setFill(); highlight.fill()
            NSColor.white.withAlphaComponent(0.95).setStroke()
            let border = NSBezierPath(rect: highlight.insetBy(dx: 1, dy: 1)); border.lineWidth = 2; border.stroke()
        }
        let hint = candidates.isEmpty ? "拖动自由框选 · Esc 取消" : windowMode ? "窗口模式：点击高亮窗口 · 空格切换 · Esc 取消" : "拖动自由框选 · 点击选窗口 · 空格切换 · Esc 取消"
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 14, weight: .medium), .foregroundColor: NSColor.white]
        let size = hint.size(withAttributes: attrs)
        let rect = NSRect(x: (bounds.width - size.width) / 2 - 16, y: bounds.height - 74, width: size.width + 32, height: size.height + 18)
        NSColor.black.withAlphaComponent(0.68).setFill(); NSBezierPath(roundedRect: rect, xRadius: 12, yRadius: 12).fill()
        hint.draw(at: NSPoint(x: rect.minX + 16, y: rect.minY + 9), withAttributes: attrs)
    }
}

@MainActor
final class ScreenshotSession {
    static let directory = FileManager.default.temporaryDirectory.appendingPathComponent("SeeSayAI-Capture-" + UUID().uuidString, isDirectory: true)
    static var ownedURLs: Set<URL> = []
    static func cleanup() {
        for url in ownedURLs { try? FileManager.default.removeItem(at: url) }
        try? FileManager.default.removeItem(at: directory); ownedURLs.removeAll()
    }
}

// SEESAY_PERFORMANCE_LOCAL_SELECTION_03: global CGEventTap removed.

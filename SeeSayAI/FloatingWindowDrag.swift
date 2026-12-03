import AppKit
import SwiftUI
import Observation

nonisolated enum FloatingDragPolicy {
    enum Decision: Equatable { case wait, useControl, moveWindow }
    static func decide(elapsed: TimeInterval, distance: CGFloat) -> Decision {
        guard distance >= 5 else { return .wait }
        return .moveWindow
    }
    static func origin(start: CGPoint, pointerStart: CGPoint, pointer: CGPoint) -> CGPoint {
        CGPoint(x: start.x + pointer.x - pointerStart.x, y: start.y + pointer.y - pointerStart.y)
    }
}

/// Dragging is restricted to explicit title handles.
@Observable @MainActor final class FloatingWindowDrag {
    static let shared = FloatingWindowDrag()

    var isDragging = false

    func register(_ window: NSWindow) {
        window.isMovable = true
        window.isMovableByWindowBackground = false
    }

    func registerTextRegion(_ view: NSView) {}

    func cancel() {
        isDragging = false
    }

    func shutdown() {
        cancel()
    }
}

struct SeeSayWindowDragHandle: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        DragView()
    }

    func updateNSView(
        _ nsView: NSView,
        context: Context
    ) {}

    private final class DragView: NSView {
        override func mouseDown(with event: NSEvent) {
            FloatingWindowDrag.shared.isDragging = true
            window?.performDrag(with: event)
            FloatingWindowDrag.shared.isDragging = false
            AppPresence.shared.finishWindowDrag()
        }
    }
}

/// Reports a text area's bounds without covering or handling any input event.
struct TextInputHitRegion: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { Region() }
    func updateNSView(_ nsView: NSView, context: Context) {}
    private final class Region: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            FloatingWindowDrag.shared.registerTextRegion(self)
        }
    }
}


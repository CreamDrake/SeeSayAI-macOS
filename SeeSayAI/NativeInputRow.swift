// SEESAY_TOOL_LOOP_V05
import AppKit
import SwiftUI

extension Notification.Name { static let seeSayFocusQuestion=Notification.Name("SeeSayAI.FocusQuestion") }

/// Real AppKit surface and controls give the entire visible bar a native mouse target.
struct NativeInputRow: NSViewRepresentable {
    @Binding var text: String
    var canSend: Bool
    var isGenerating: Bool = false
    var didComplete: Bool = false
    var onPause: () -> Void = {}
    var canCapture: Bool
    var canRecord: Bool
    let onCapture: () -> Void
    let onFiles: () -> Void
    let onVoice: () -> Void
    var onHistory: () -> Void = {}
    let onSend: () -> Void
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeNSView(context: Context) -> Surface {
        let view = Surface()
        view.field.delegate = context.coordinator
        for (control, selector) in [(view.capture,#selector(Coordinator.capture)),(view.files,#selector(Coordinator.files)),(view.voice,#selector(Coordinator.voice)),(view.history,#selector(Coordinator.history)),(view.send,#selector(Coordinator.send))] {
            control.target = context.coordinator; control.action = selector
        }
        updateNSView(view,context:context)
        return view
    }
    func updateNSView(_ view: Surface, context: Context) {
        context.coordinator.parent = self
        // Animation ticks must never rewrite an active field editor or its IME composition.
        if context.coordinator.lastModelText != text {
            if context.coordinator.lastNativeText != text {
                if let editor = view.field.currentEditor() as? NSTextView {
                    if !editor.hasMarkedText() { view.field.stringValue = text; editor.string = text }
                } else { view.field.stringValue = text }
            }
            context.coordinator.lastModelText = text
        }
        view.ensureControlLayout()
        view.capture.isEnabled = canCapture; view.capture.alphaValue = canCapture ? 1 : 0.4
        view.voice.isEnabled = canRecord; view.voice.alphaValue = canRecord ? 1 : 0.4
        view.send.isEnabled = canSend || isGenerating
        view.send.alphaValue = (canSend || isGenerating || didComplete) ? 1 : 0.4
        let icon = isGenerating ? "pause.fill" : ((didComplete && !canSend) ? "checkmark" : "arrow.up")
        view.send.image = NSImage(systemSymbolName: icon,
            accessibilityDescription: isGenerating ? "暂停并保留已生成内容" : "发送问题")?
            .withSymbolConfiguration(.init(pointSize: 15, weight: .semibold))
        view.send.toolTip = isGenerating ? "暂停回答并保存快照，稍后可继续" :
            ((didComplete && !canSend) ? "回答已完成" : "发送问题")
        view.send.setAccessibilityLabel(view.send.toolTip)
        view.refreshAppearance()
    }
    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: NativeInputRow
        var lastModelText: String?
        var lastNativeText: String?
        init(_ parent: NativeInputRow) { self.parent = parent }
        func controlTextDidChange(_ notification: Notification) {
            if let field = notification.object as? NSTextField {
                let value = (field.currentEditor() as? NSTextView)?.string ?? field.stringValue
                lastNativeText = value; parent.text = value
            }
        }
        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            if selector == #selector(NSResponder.insertNewline(_:)), !textView.hasMarkedText() {
                if parent.canSend { parent.onSend() }; return true
            }
            return false
        }
        @objc func capture() { if parent.canCapture { parent.onCapture() } }
        @objc func files() { parent.onFiles() }
        @objc func voice() { if parent.canRecord { parent.onVoice() } }
        @objc func history() { parent.onHistory() }
        @objc func send() {
            if parent.isGenerating { parent.onPause() }
            else if parent.canSend { parent.onSend() }
        }
    }
    final class Action: NSButton {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }
    final class LeftArea: NSView {
        weak var owner: Surface?
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) { owner?.focus() }
        override func resetCursorRects() { addCursorRect(bounds,cursor:.iBeam) }
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); FloatingWindowDrag.shared.registerTextRegion(self) }
    }
    final class CenteredFieldCell: NSTextFieldCell {
        override func drawingRect(forBounds rect:NSRect) -> NSRect {
            var result=super.drawingRect(forBounds:rect)
            let height=min(result.height,cellSize(forBounds:rect).height)
            result.origin.y += (result.height-height)/2;result.size.height=height
            return result
        }
        override func edit(withFrame rect:NSRect,in view:NSView,editor:NSText,delegate:Any?,event:NSEvent?) {
            super.edit(withFrame:drawingRect(forBounds:rect),in:view,editor:editor,delegate:delegate,event:event)
        }
        override func select(withFrame rect:NSRect,in view:NSView,editor:NSText,delegate:Any?,start:Int,length:Int) {
            super.select(withFrame:drawingRect(forBounds:rect),in:view,editor:editor,delegate:delegate,start:start,length:length)
        }
    }
    final class QuestionField: NSTextField {
        override var acceptsFirstResponder: Bool { true }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) {
            NSApp.activate(ignoringOtherApps: true); window?.makeKeyAndOrderFront(nil)
            super.mouseDown(with: event)
        }
    }
    final class Surface: NSView {
        let field = QuestionField(string: "")
        let capture = Action(), files = Action(), voice = Action(), history = Action(), send = Action()
        private let left = LeftArea()
        private var focusObserver:NSObjectProtocol?
        private var lastAppearanceIsDark: Bool?
        private var isDark: Bool { effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua }
        override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); refreshAppearance(); needsDisplay = true }
        func refreshAppearance() {
            guard lastAppearanceIsDark != isDark else { return }
            lastAppearanceIsDark = isDark
            field.textColor = isDark ? SeeSayTheme.nightInk : SeeSayTheme.mintInk
            field.placeholderAttributedString = NSAttributedString(string: "输入你想问的问题…", attributes: [
                .foregroundColor: (isDark ? SeeSayTheme.nightInk : SeeSayTheme.mintInk).withAlphaComponent(0.67),
                .font: NSFont.systemFont(ofSize: 14)
            ])
            for button in [capture, files, voice, history] {
                button.contentTintColor = isDark ? SeeSayTheme.nightInk : SeeSayTheme.mintInk
                button.layer?.backgroundColor = (isDark ? SeeSayTheme.nightHigh : SeeSayTheme.lightControl).cgColor
                button.layer?.borderColor = (isDark ? SeeSayTheme.nightInk.withAlphaComponent(0.24) : NSColor.white.withAlphaComponent(0.9)).cgColor
            }
            send.layer?.backgroundColor = (isDark ? SeeSayTheme.nightInk : SeeSayTheme.lightSend).cgColor
            send.contentTintColor = isDark ? SeeSayTheme.nightBase : .white
        }
        private var lastLayoutSize: NSSize = .zero
        override var isFlipped: Bool { true }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override init(frame frameRect: NSRect) {
            super.init(frame:frameRect)
            left.owner = self; addSubview(left)
            field.cell=CenteredFieldCell(textCell:"")
            field.isEditable = true; field.isSelectable = true; field.isBordered = false; field.isBezeled = false
            field.drawsBackground = false; field.focusRingType = .none
            field.font = .systemFont(ofSize:14)
            field.textColor = NSColor(calibratedWhite:0.09,alpha:1)
            field.placeholderString = "输入你想问的问题…"
            field.setAccessibilityIdentifier("questionInput"); field.setAccessibilityLabel("输入问题")
            addSubview(field)
            prepare(capture,symbol:"viewfinder",label:"框选截图")
            prepare(files,symbol:"paperclip",label:"添加附件")
            prepare(voice,symbol:"mic",label:"智能语音")
            prepare(history,symbol:"clock.arrow.circlepath",label:"历史问答")
            prepare(send,symbol:"arrow.up",label:"发送问题")
            send.layer?.cornerRadius = 15.5
            send.layer?.backgroundColor = NSColor(calibratedRed:0.12,green:0.34,blue:0.27,alpha:1).cgColor
            send.contentTintColor = .white
            send.setAccessibilityIdentifier("sendQuestion")
            focusObserver=NotificationCenter.default.addObserver(forName:.seeSayFocusQuestion,object:nil,queue:.main) { [weak self] _ in
                Task { @MainActor [weak self] in self?.focus() }
            }
        }
        deinit { if let focusObserver { NotificationCenter.default.removeObserver(focusObserver) } }
        required init?(coder:NSCoder) { fatalError("init(coder:) has not been implemented") }
        private func prepare(_ button:Action,symbol:String,label:String) {
            button.isBordered = false; button.bezelStyle = .regularSquare; button.imagePosition = .imageOnly
            button.image = NSImage(systemSymbolName:symbol,accessibilityDescription:label)?.withSymbolConfiguration(.init(pointSize:15,weight:.regular))
            button.contentTintColor = NSColor(calibratedRed:0.1,green:0.29,blue:0.24,alpha:1)
            button.wantsLayer = true; button.layer?.cornerRadius = 9
            button.layer?.backgroundColor = NSColor(calibratedRed:0.94,green:0.99,blue:0.97,alpha:1).cgColor
            button.layer?.borderColor = NSColor.white.withAlphaComponent(0.9).cgColor; button.layer?.borderWidth = 0.8
            button.layer?.shadowColor = NSColor.black.cgColor; button.layer?.shadowOpacity = 0.18
            button.layer?.shadowRadius = 4; button.layer?.shadowOffset = CGSize(width:0,height:3)
            button.focusRingType = .none
            button.toolTip = label + " · 点击使用，长按拖动窗口"
            button.setAccessibilityLabel(label); button.setAccessibilityIdentifier(label)
            addSubview(button)
        }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            window?.ignoresMouseEvents = false
            if let window { FloatingWindowDrag.shared.register(window) }
        }
        override func setFrameSize(_ newSize: NSSize) {
            super.setFrameSize(newSize); ensureControlLayout()
        }
        override func layout() { super.layout(); ensureControlLayout() }
        func ensureControlLayout() {
            guard bounds.width > 0, bounds.height > 0, lastLayoutSize != bounds.size else { return }
            lastLayoutSize = bounds.size
            let side = max(0,(bounds.width - 36 - 112)/2)
            left.frame = NSRect(x:0,y:0,width:max(0,bounds.midX-44),height:54)
            field.frame = NSRect(x:18,y:10,width:side,height:34)
            let start = bounds.width - 18 - 191
            capture.frame = NSRect(x:start,y:10,width:32,height:34)
            files.frame = NSRect(x:start+40,y:10,width:32,height:34)
            voice.frame = NSRect(x:start+80,y:10,width:32,height:34)
            history.frame = NSRect(x:start+120,y:10,width:32,height:34)
            send.frame = NSRect(x:start+160,y:11.5,width:31,height:31)
            window?.invalidateShadow()
        }
        override func draw(_ dirtyRect:NSRect) {
            super.draw(dirtyRect)
            guard let context=NSGraphicsContext.current?.cgContext else { return }
            let path=CGPath(roundedRect:bounds,cornerWidth:27,cornerHeight:27,transform:nil)
            context.saveGState();context.addPath(path);context.clip()
            // The procedural SwiftUI surface is below this native mouse-owning view.
            // Keeping this backing transparent avoids drawing/animating the same bar twice.
            context.restoreGState()
            context.setStrokeColor(NSColor.white.withAlphaComponent(isDark ? 0.15 : 0.86).cgColor);context.setLineWidth(1)
            context.addPath(CGPath(roundedRect:bounds.insetBy(dx:0.5,dy:0.5),cornerWidth:26.5,cornerHeight:26.5,transform:nil));context.strokePath()
        }
        override func hitTest(_ point:NSPoint) -> NSView? {
            let local=convert(point,from:superview)
            guard bounds.contains(local) else { return nil }
            // Leave the overlaid glass sphere to SwiftUI; the rest belongs to this native row.
            if hypot(local.x-bounds.midX,local.y-bounds.midY) < 44 { return nil }
            return super.hitTest(point) ?? self
        }
        override func mouseDown(with event:NSEvent) {
            NSApp.activate(ignoringOtherApps:true);window?.makeKeyAndOrderFront(nil)
            let point=convert(event.locationInWindow,from:nil)
            if point.x < bounds.midX { focus() }
            // A click in every other part is deliberately consumed here, never forwarded to the desktop.
        }
        func focus() {
            NSApp.activate(ignoringOtherApps:true);window?.makeKeyAndOrderFront(nil)
            field.selectText(nil)
            if let editor=field.currentEditor() { editor.selectedRange=NSRange(location:field.stringValue.utf16.count,length:0) }
            DispatchQueue.main.async { [weak self] in
                guard let self, let window = self.window, window.isVisible else { return }
                if self.field.currentEditor() == nil {
                    window.makeKeyAndOrderFront(nil); self.field.selectText(nil)
                    self.field.currentEditor()?.selectedRange = NSRange(location:self.field.stringValue.utf16.count,length:0)
                }
            }
        }
    }
}

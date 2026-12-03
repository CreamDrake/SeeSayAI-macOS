import AppKit
import SwiftUI
import Carbon
import Observation

nonisolated enum ShortcutAction:String,CaseIterable,Codable,Identifiable {
    case wake,capture,voice,history,newConversation,collapse,settings
    var id:String { rawValue }
    var eventID:UInt32 { UInt32(Self.allCases.firstIndex(of:self)!+1) }
    var title:String {
        switch self { case .wake:return "唤醒 / 休眠";case .capture:return "区域 / 窗口截图";case .voice:return "智能语音";case .history:return "历史问答";case .newConversation:return "新对话";case .collapse:return "收起回答区";case .settings:return "打开设置" }
    }
}
nonisolated struct ShortcutChord:Codable,Equatable {
    let keyCode:UInt32
    let modifiers:UInt
    let keyLabel:String
    var flags:NSEvent.ModifierFlags { NSEvent.ModifierFlags(rawValue:modifiers).intersection([.command,.control,.option,.shift]) }
    var label:String {
        (flags.contains(.control) ? "⌃":"")+(flags.contains(.option) ? "⌥":"")+(flags.contains(.shift) ? "⇧":"")+(flags.contains(.command) ? "⌘":"")+keyLabel
    }
    var carbon:UInt32 {
        (flags.contains(.command) ? UInt32(cmdKey):0) | (flags.contains(.control) ? UInt32(controlKey):0) | (flags.contains(.option) ? UInt32(optionKey):0) | (flags.contains(.shift) ? UInt32(shiftKey):0)
    }
    static let defaults:[String:Self]=[
        ShortcutAction.wake.rawValue:.init(keyCode:49,modifiers:NSEvent.ModifierFlags([.control,.option]).rawValue,keyLabel:"空格"),
        ShortcutAction.capture.rawValue:.init(keyCode:1,modifiers:NSEvent.ModifierFlags([.control,.option]).rawValue,keyLabel:"S")]
    static func validation(_ chord:Self,action:ShortcutAction,bindings:[String:Self]) -> String? {
        guard chord.keyCode<256,!chord.flags.intersection([.command,.control,.option]).isEmpty else { return "请包含 Command、Control 或 Option，避免影响普通输入。" }
        let reserved:[(UInt32,NSEvent.ModifierFlags)]=[(12,.command),(48,.command),(49,.command),(49,[.command,.option]),(53,[.command,.option]),(12,[.command,.control])]
        if reserved.contains(where:{$0.0==chord.keyCode && $0.1==chord.flags}) { return "这是 macOS 保留组合，请换一个快捷键。" }
        if bindings.contains(where:{$0.key != action.rawValue && $0.value.keyCode==chord.keyCode && $0.value.flags==chord.flags}) { return "此组合已用于另一个 SeeSay AI 操作。" }
        return nil
    }
    static func from(_ event:NSEvent) -> Self {
        let special:[UInt16:String]=[49:"空格",36:"↩",48:"⇥",51:"⌫",53:"Esc",123:"←",124:"→",125:"↓",126:"↑",122:"F1",120:"F2",99:"F3",118:"F4",96:"F5",97:"F6",98:"F7",100:"F8",101:"F9",109:"F10",103:"F11",111:"F12"]
        return .init(keyCode:UInt32(event.keyCode),modifiers:event.modifierFlags.intersection([.command,.control,.option,.shift]).rawValue,keyLabel:special[event.keyCode] ?? String((event.charactersIgnoringModifiers ?? "?").uppercased().prefix(12)))
    }
}

@Observable @MainActor final class ShortcutManager {
    static let shared=ShortcutManager()
    private(set) var bindings:[String:ShortcutChord]
    private(set) var status=""
    private var refs:[String:EventHotKeyRef]=[:]
    private var handler:EventHandlerRef?
    private var actionHandler:((ShortcutAction)->Void)?
    private var started=false
    private let defaults:UserDefaults
    private let storageKey="SeeSayAI.Shortcuts.v1"
    init(defaults:UserDefaults = .standard) {
        self.defaults=defaults
        let stored=defaults.data(forKey:storageKey).flatMap{try? JSONDecoder().decode([String:ShortcutChord].self,from:$0)}
        bindings=stored ?? ShortcutChord.defaults
        bindings=bindings.filter { ShortcutAction(rawValue:$0.key) != nil && $0.value.keyCode<256 }
    }
    func start(action:@escaping(ShortcutAction)->Void) {
        actionHandler=action;guard !started else { return };started=true
        var type=EventTypeSpec(eventClass:OSType(kEventClassKeyboard),eventKind:UInt32(kEventHotKeyPressed))
        let code=InstallEventHandler(GetApplicationEventTarget(),{ _,event,_ in
            guard let event else { return noErr };var id=EventHotKeyID()
            guard GetEventParameter(event,EventParamName(kEventParamDirectObject),EventParamType(typeEventHotKeyID),nil,MemoryLayout<EventHotKeyID>.size,nil,&id)==noErr else { return noErr }
            let number=id.id
            DispatchQueue.main.async { ShortcutManager.shared.dispatch(number) };return noErr
        },1,&type,nil,&handler)
        guard code==noErr else { status="无法注册全局快捷键，可继续使用菜单栏。";return }
        registerMissing()
    }
    private func dispatch(_ id:UInt32) { if let action=ShortcutAction.allCases.first(where:{$0.eventID==id}) { actionHandler?(action) } }
    private func register(_ chord:ShortcutChord,action:ShortcutAction) -> EventHotKeyRef? {
        var reference:EventHotKeyRef?
        let code=RegisterEventHotKey(chord.keyCode,chord.carbon,EventHotKeyID(signature:OSType(0x53534149),id:action.eventID),GetApplicationEventTarget(),0,&reference)
        return code==noErr ? reference:nil
    }
    private func registerMissing() {
        guard started,handler != nil else { return }
        var failures:[String]=[]
        for action in ShortcutAction.allCases where refs[action.rawValue]==nil {
            guard let chord=bindings[action.rawValue] else { continue }
            if let ref=register(chord,action:action) { refs[action.rawValue]=ref } else { failures.append(action.title) }
        }
        if !failures.isEmpty { status="无法启用："+failures.joined(separator:"、")+"。可能被系统或其他应用占用。" }
        else if status.hasPrefix("无法启用：") { status="" }
    }
    @discardableResult func set(_ action:ShortcutAction,chord:ShortcutChord?) -> Bool {
        if let chord,let error=ShortcutChord.validation(chord,action:action,bindings:bindings) { status=error;return false }
        if started,handler==nil { status="快捷键服务不可用，请重启 App 后重试。";return false }
        if let chord,started {
            if bindings[action.rawValue]==chord,refs[action.rawValue] != nil { return true }
            guard let new=register(chord,action:action) else { status="这个组合被系统或其他应用占用，原快捷键已保留。";return false }
            if let old=refs.removeValue(forKey:action.rawValue) { UnregisterEventHotKey(old) }
            refs[action.rawValue]=new
        } else if let old=refs.removeValue(forKey:action.rawValue) { UnregisterEventHotKey(old) }
        bindings[action.rawValue]=chord;persist();status="快捷键已更新，立即生效。";return true
    }
    func beginRecording() { for ref in refs.values { UnregisterEventHotKey(ref) };refs=[:] }
    func endRecording() { registerMissing() }
    func restoreDefaults() {
        let old=bindings;beginRecording();bindings=ShortcutChord.defaults;status="";registerMissing()
        if !status.isEmpty { beginRecording();bindings=old;registerMissing();status="默认快捷键被占用，原配置已保留。" }
        else { persist();status="已恢复默认快捷键。" }
    }
    private func persist() { if let data=try? JSONEncoder().encode(bindings) { defaults.set(data,forKey:storageKey) } }
    func label(_ action:ShortcutAction) -> String { bindings[action.rawValue]?.label ?? "未设置" }
    func shutdown() { beginRecording();if let handler { RemoveEventHandler(handler) };handler=nil;started=false }
}

struct ShortcutSettingsView:View {
    @State private var manager=ShortcutManager.shared
    @Environment(\.colorScheme) private var scheme
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            HStack { Label("快捷键",systemImage:"keyboard").font(.system(size:15,weight:.semibold));Spacer();Button("恢复默认") { manager.restoreDefaults() }.font(.system(size:11)) }
            Text("点击组合键后录入。Esc 取消；清除后可从菜单栏操作。以下快捷键在其他应用前台也有效。")
                .font(.system(size:11)).foregroundStyle(SeeSayTheme.readableMuted(scheme))
            ForEach(ShortcutAction.allCases) { action in
                HStack {
                    Text(action.title).font(.system(size:12));Spacer()
                    ShortcutRecorder(title:manager.label(action)) { chord in manager.set(action,chord:chord) }.frame(width:160,height:29)
                    Button { manager.set(action,chord:nil) } label: { Image(systemName:"xmark.circle").frame(width:22,height:22) }.buttonStyle(.borderless).help("停用这个快捷键")
                }
            }
            if !manager.status.isEmpty { Text(manager.status).font(.system(size:11)).foregroundStyle(SeeSayTheme.readableMuted(scheme)).fixedSize(horizontal:false,vertical:true) }
        }.padding(16).foregroundStyle(SeeSayTheme.readableInk(scheme)).background(SeeSayTheme.cardSurface(scheme),in:RoundedRectangle(cornerRadius:16))
    }
}
private struct ShortcutRecorder:NSViewRepresentable {
    let title:String
    let receive:(ShortcutChord)->Bool
    func makeNSView(context:Context) -> Recorder { Recorder() }
    func updateNSView(_ view:Recorder,context:Context) { view.normalTitle=title;view.receive=receive;if !view.recording { view.title=title } }
    final class Recorder:NSButton {
        var normalTitle="未设置",recording=false
        private var monitor:Any?
        private var resignObserver:NSObjectProtocol?
        var receive:((ShortcutChord)->Bool)?
        override var acceptsFirstResponder:Bool { true }
        override init(frame:NSRect) { super.init(frame:frame);bezelStyle = .rounded;target=self;action=#selector(begin);setAccessibilityLabel("录制快捷键") }
        required init?(coder:NSCoder) { fatalError() }
        @objc private func begin() {
            guard !recording else { return };recording=true;ShortcutManager.shared.beginRecording();title="按组合键，Esc 取消";window?.makeFirstResponder(self)
            resignObserver=NotificationCenter.default.addObserver(forName:NSWindow.didResignKeyNotification,object:window,queue:.main) { [weak self] _ in
                Task { @MainActor [weak self] in self?.stop() }
            }
            monitor=NSEvent.addLocalMonitorForEvents(matching:.keyDown) { [weak self] event in
                guard let self,self.recording else { return event }
                self.keyDown(with:event);return nil
            }
        }
        override func keyDown(with event:NSEvent) {
            guard recording else { super.keyDown(with:event);return }
            if event.keyCode != 53 { _=receive?(ShortcutChord.from(event)) }
            stop();window?.makeFirstResponder(nil)
        }
        private func stop() { guard recording else { return };recording=false;if let resignObserver { NotificationCenter.default.removeObserver(resignObserver);self.resignObserver=nil };if let monitor { NSEvent.removeMonitor(monitor);self.monitor=nil };title=normalTitle;ShortcutManager.shared.endRecording() }
        override func resignFirstResponder() -> Bool { stop();return super.resignFirstResponder() }
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow();if window==nil { stop() } }
    }
}

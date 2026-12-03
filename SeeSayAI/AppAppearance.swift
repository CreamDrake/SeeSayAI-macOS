import AppKit
import SwiftUI
import Observation

@Observable @MainActor final class AppAppearance {
    static let shared=AppAppearance()
    private(set) var systemIsDark=false
    private var observation: NSKeyValueObservation?
    private var token: NSObjectProtocol?
    private init() {
        refresh()
        observation=NSApplication.shared.observe(\.effectiveAppearance,options:[.new]) { _,_ in
            Task { @MainActor in AppAppearance.shared.refresh() }
        }
        token=DistributedNotificationCenter.default().addObserver(forName:NSNotification.Name("AppleInterfaceThemeChangedNotification"),object:nil,queue:.main) { _ in
            Task { @MainActor in AppAppearance.shared.refresh() }
        }
    }
    private func refresh() { systemIsDark=NSApplication.shared.effectiveAppearance.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua }
    func scheme(_ selection: String) -> ColorScheme {
        selection == "dark" ? .dark : selection == "light" ? .light : systemIsDark ? .dark : .light
    }
}

/// Explicitly clears a former manual NSWindow appearance when returning to system mode.
struct SeeSayAppearanceBridge: NSViewRepresentable {
    let selection: String
    func makeNSView(context: Context) -> Surface { Surface() }
    func updateNSView(_ view: Surface,context: Context) { view.selection=selection;view.apply() }
    final class Surface: NSView {
        var selection="system"
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow();apply() }
        func apply() {
            let desired: NSAppearance?=selection == "dark" ? NSAppearance(named:.darkAqua) : selection == "light" ? NSAppearance(named:.aqua) : nil
            if window?.appearance?.name != desired?.name { window?.appearance=desired }
            appearance=nil
        }
    }
}

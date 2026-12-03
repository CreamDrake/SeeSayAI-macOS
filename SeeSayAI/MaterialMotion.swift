import SwiftUI

/// Local elapsed time excludes sleep and window dragging, so resuming does not jump.
nonisolated struct MaterialPlayback {
    private(set) var elapsed: TimeInterval = 0
    private(set) var resumedAt: TimeInterval
    private(set) var paused = false
    init(now: TimeInterval = Date.timeIntervalSinceReferenceDate) { resumedAt = now }
    func time(at now: TimeInterval) -> TimeInterval { elapsed + (paused ? 0 : max(0,now-resumedAt)) }
    mutating func setPaused(_ value: Bool, at now: TimeInterval) {
        guard value != paused else { return }
        elapsed = time(at:now); resumedAt = now; paused = value
    }
}

nonisolated struct DropVortexEnvelope {
    private(set) var from = 0.0
    private(set) var target = 0.0
    private(set) var startedAt = 0.0
    func level(at now: TimeInterval) -> Double {
        let duration = target > from ? 0.24 : 0.42
        let x = min(1,max(0,(now-startedAt)/duration))
        return from+(target-from)*x*x*(3-2*x)
    }
    mutating func setActive(_ active: Bool, at now: TimeInterval) {
        from = level(at:now); target = active ? 1 : 0; startedAt = now
    }
}

private struct MaterialSceneSizeKey: EnvironmentKey {
    static let defaultValue = CGSize(width:920,height:650)
}
extension EnvironmentValues {
    var seeSayMaterialSceneSize: CGSize {
        get { self[MaterialSceneSizeKey.self] }
        set { self[MaterialSceneSizeKey.self] = newValue }
    }
}

struct SeeSayMaterialTimeline<Content: View>: View {
    var running = true
    @ViewBuilder let content: (Double) -> Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var playback = MaterialPlayback()
    private var paused: Bool { reduceMotion || !running || !AppPresence.shared.awake || FloatingWindowDrag.shared.isDragging }
    var body: some View {
        TimelineView(.animation(minimumInterval:1.0/24,paused:paused)) { timeline in
            content(reduceMotion ? 0 : playback.time(at:timeline.date.timeIntervalSinceReferenceDate))
        }
        .onAppear { playback.setPaused(paused,at:Date.timeIntervalSinceReferenceDate) }
        .onChange(of:paused) { _, value in playback.setPaused(value,at:Date.timeIntervalSinceReferenceDate) }
    }
}

struct SeeSayDropVortex: View {
    var active: Bool
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var envelope = DropVortexEnvelope()
    @State private var running = false
    var body: some View {
        SeeSayMaterialTimeline(running:running) { time in
            Canvas { context,size in
                let level = reduceMotion ? (active ? 1.0 : 0.0) : envelope.level(at:Date.timeIntervalSinceReferenceDate)
                context.withCGContext {
                    LiquidSandRenderer.drawVortex(in:$0,size:size,time:time,night:scheme == .dark,level:level)
                }
            }
        }
        .task(id:active) {
            envelope.setActive(active,at:Date.timeIntervalSinceReferenceDate)
            if active { running = true }
            else {
                do { try await Task.sleep(for:.milliseconds(440)) } catch { return }
                running = false
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

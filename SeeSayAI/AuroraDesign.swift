import SwiftUI

private enum Finish {
    static let ink = Color(red: 0.10, green: 0.24, blue: 0.21)
    static let mint = Color(red: 0.48, green: 0.82, blue: 0.68)
    static let edge = Color(red: 0.17, green: 0.42, blue: 0.34)
}

struct AuroraOrb: View {
    var isWorking = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var hovering = false
    @State private var epoch = Date()

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion || !AppPresence.shared.awake || FloatingWindowDrag.shared.isDragging)) { timeline in
            let time = reduceMotion ? 0 : timeline.date.timeIntervalSince(epoch)
            ZStack {
                Ellipse().fill(Finish.edge.opacity(0.13)).frame(width: 52, height: 8)
                    .blur(radius: 7).offset(y: 43)
                ZStack {
                    Canvas { context, size in
                        context.withCGContext { cg in
                            AuroraCurtainRenderer.draw(in: cg, size: size, time: time, night: scheme == .dark)
                        }
                    }

                }.frame(width: 88, height: 88).clipShape(Circle())
                    .shadow(color: Color.black.opacity(hovering ? 0.34 : 0.28), radius: hovering ? 13 : 11, y: 9)
                    .scaleEffect(hovering && !reduceMotion ? 1.025 : 1)
            }
        }.frame(width: 88, height: 88)
            .onHover { hovering = $0 }
            .animation(reduceMotion ? nil : .spring(response: 0.48, dampingFraction: 0.85), value: hovering)
            .accessibilityElement(children: .ignore).accessibilityLabel("SeeSay AI 演示场景")
    }
}

struct AuroraInputSurface: View {
    let height: CGFloat
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        RoundedRectangle(cornerRadius: height > 100 ? 28 : height / 2, style: .continuous)
            .fill(LinearGradient(colors: [SeeSayTheme.surface, SeeSayTheme.tint, SeeSayTheme.well], startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(SeeSayLiquidSand(strength: 0.90, role: .input).clipShape(RoundedRectangle(cornerRadius: height > 100 ? 28 : height / 2, style: .continuous)))
            .overlay(RoundedRectangle(cornerRadius: height > 100 ? 28 : height / 2).strokeBorder(SeeSayTheme.edge, lineWidth: 1))
            .frame(height: height)
            .shadow(color: .black.opacity(scheme == .dark ? 0.22 : 0.20), radius: 12, x: 0, y: 8)
            .allowsHitTesting(false)
    }
}

struct AuroraPressStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .opacity(!enabled ? 0.35 : configuration.isPressed ? 0.82 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: configuration.isPressed)
    }
}

struct AuroraCapability: View {
    let text: String
    let symbol: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false
    var body: some View {
        Label(text, systemImage: symbol).font(.system(size: 11, weight: .medium))
            .foregroundStyle(SeeSayTheme.accent)
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 10).fill(LinearGradient(
                colors: [SeeSayTheme.surface, SeeSayTheme.tint, SeeSayTheme.well],
                startPoint: .topLeading, endPoint: .bottomTrailing)))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(SeeSayTheme.edge, lineWidth: 1))
            .shadow(color: .teal.opacity(hovering ? 0.17 : 0.08), radius: hovering ? 8 : 4, y: hovering ? 4 : 2)
            .offset(y: hovering && !reduceMotion ? -2 : 0)
            .onHover { hovering = $0 }
            .animation(reduceMotion ? nil : .spring(response: 0.40, dampingFraction: 0.75), value: hovering)
            .accessibilityElement(children: .ignore).accessibilityLabel(text)
    }
}

/// Opaque mint surfaces keep small controls readable over bright or detailed desktops.
struct AuroraChromeSurface<S: InsettableShape>: View {
    let shape: S
    var body: some View {
        shape.fill(LinearGradient(colors: [SeeSayTheme.surface, SeeSayTheme.tint], startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(shape.strokeBorder(SeeSayTheme.edge, lineWidth: 0.8))
            .allowsHitTesting(false)
    }
}

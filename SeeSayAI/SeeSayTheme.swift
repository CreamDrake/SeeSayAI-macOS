import SwiftUI
import AppKit

enum SeeSayTheme {
    static func adaptive(_ light: NSColor, _ dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
        })
    }
    static func readableInk(_ scheme:ColorScheme) -> Color { Color(nsColor:scheme == .dark ? nightInk:mintInk) }
    static func readableMuted(_ scheme:ColorScheme) -> Color { readableInk(scheme).opacity(0.78) }
    static func popoverSurface(_ scheme:ColorScheme) -> Color { Color(nsColor:scheme == .dark ? nightBase:lightControl) }
    static func cardSurface(_ scheme:ColorScheme) -> Color { Color(nsColor:scheme == .dark ? nightMid:lightControl) }
    static let ink = Color.primary
    static let muted = Color.secondary
    static let mintInk = NSColor(srgbRed: 0.10, green: 0.30, blue: 0.23, alpha: 1)
    static let nightInk = NSColor(srgbRed: 0.91, green: 0.94, blue: 0.98, alpha: 1)
    static let gold = NSColor(srgbRed: 0.92, green: 0.82, blue: 0.60, alpha: 1)
    static let nightBase = NSColor(srgbRed: 0.045, green: 0.085, blue: 0.18, alpha: 1)
    static let nightMid = NSColor(srgbRed: 0.075, green: 0.17, blue: 0.30, alpha: 1)
    static let nightHigh = NSColor(srgbRed: 0.11, green: 0.23, blue: 0.36, alpha: 1)
    static let lightControl = NSColor(srgbRed: 0.94, green: 0.995, blue: 0.97, alpha: 1)
    static let lightSend = NSColor(srgbRed: 0.12, green: 0.34, blue: 0.27, alpha: 1)
    static let lightInput = [NSColor(srgbRed: 0.93, green: 0.995, blue: 0.96, alpha: 1), NSColor(srgbRed: 0.72, green: 0.95, blue: 0.84, alpha: 1), NSColor(srgbRed: 0.74, green: 0.94, blue: 0.93, alpha: 1)]
    static let accent = adaptive(NSColor(srgbRed: 0.10, green: 0.40, blue: 0.30, alpha: 1), nightInk)
    static let surface = adaptive(NSColor(srgbRed: 0.87, green: 0.97, blue: 0.92, alpha: 1), nightMid)
    static let well = adaptive(NSColor(srgbRed: 0.76, green: 0.91, blue: 0.85, alpha: 1), nightHigh)
    static let edge = adaptive(NSColor.white.withAlphaComponent(0.90), NSColor(srgbRed: 0.61, green: 0.74, blue: 0.91, alpha: 0.32))
    static let tint = adaptive(NSColor(srgbRed: 0.65, green: 0.89, blue: 0.81, alpha: 1), nightHigh)
    static let panelTop = adaptive(NSColor(srgbRed: 0.76, green: 0.93, blue: 0.85, alpha: 1), nightBase)
    static let panelBottom = adaptive(NSColor(srgbRed: 0.62, green: 0.86, blue: 0.78, alpha: 1), nightMid)
    static let answerTop = adaptive(NSColor(srgbRed: 0.83, green: 0.96, blue: 0.89, alpha: 1), nightMid)
    static let answerBottom = adaptive(NSColor(srgbRed: 0.74, green: 0.92, blue: 0.84, alpha: 1), nightHigh)
    static let modeTray = adaptive(NSColor(srgbRed: 0.67, green: 0.89, blue: 0.80, alpha: 1), nightBase)
    static let modeWhite = adaptive(NSColor(srgbRed: 0.98, green: 1, blue: 0.99, alpha: 1), NSColor(srgbRed: 0.92, green: 0.96, blue: 1, alpha: 1))
    static let modeSelectedInk = Color(nsColor: mintInk)
    static let modeNightSelectedInk = Color(nsColor: nightBase)
    static let modeRestingInk = adaptive(mintInk, nightInk)
    static let focus = adaptive(NSColor(srgbRed: 0.06, green: 0.39, blue: 0.29, alpha: 1), nightInk)
    static func scheme(_ selection: String) -> ColorScheme? { selection == "light" ? .light : selection == "dark" ? .dark : nil }
}

struct SeeSayPanelSurface: View {
    var radius: CGFloat = 24
    var body: some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(LinearGradient(colors: [SeeSayTheme.panelTop, SeeSayTheme.panelBottom], startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(SeeSayLiquidSand(strength: 0.90, role: .panel).clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous)))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(SeeSayTheme.edge, lineWidth: 1))
            .shadow(color: .black.opacity(0.14), radius: 18, x: 0, y: 10)
            .allowsHitTesting(false)
    }
}

/// Small controls keep a quiet fixed white star field; animated stars belong to large surfaces.
/// Shared by SwiftUI surfaces and the real AppKit input row; never a mouse target.
enum SeeSayNightSky {
    static func draw(in context: CGContext, bounds: CGRect, density: CGFloat = 0.00020) {
        guard bounds.width > 0, bounds.height > 0 else { return }
        let count = min(100, max(4, Int(bounds.width * bounds.height * density)))
        func fraction(_ seed: UInt64) -> CGFloat {
            var value = seed &+ 0x9e3779b97f4a7c15
            value = (value ^ (value >> 30)) &* 0xbf58476d1ce4e5b9
            value = (value ^ (value >> 27)) &* 0x94d049bb133111eb
            return CGFloat((value ^ (value >> 31)) & 0xffffff) / CGFloat(0xffffff)
        }
        context.saveGState()
        for index in 0..<count {
            let seed = UInt64(index * 7 + 19)
            let point = CGPoint(x: bounds.minX + fraction(seed) * bounds.width, y: bounds.minY + fraction(seed + 1) * bounds.height)
            let bright = index % 13 == 0
            let radius: CGFloat = bright ? 1.05 : 0.35 + fraction(seed + 2) * 0.40
            context.setFillColor(SeeSayTheme.nightInk.withAlphaComponent(bright ? 0.75 : 0.28 + fraction(seed + 3) * 0.30).cgColor)
            context.fillEllipse(in: CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2))
            if bright {
                context.setStrokeColor(SeeSayTheme.nightInk.withAlphaComponent(0.32).cgColor)
                context.setLineWidth(0.55)
                context.move(to: CGPoint(x: point.x - 2.8, y: point.y))
                context.addLine(to: CGPoint(x: point.x + 2.8, y: point.y))
                context.move(to: CGPoint(x: point.x, y: point.y - 2.8))
                context.addLine(to: CGPoint(x: point.x, y: point.y + 2.8))
                context.strokePath()
            }
        }
        context.restoreGState()
    }
}

struct SeeSayStarfield: View {
    var density: CGFloat = 0.00020
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        Canvas { context, size in
            guard scheme == .dark else { return }
            context.withCGContext { SeeSayNightSky.draw(in: $0, bounds: CGRect(origin: .zero, size: size), density: density) }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct SeeSayAnswerSurface: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 16, style: .continuous)
            .fill(LinearGradient(colors: [SeeSayTheme.answerTop, SeeSayTheme.answerBottom], startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(SeeSayLiquidSand(strength: 0.90, role: .answer).clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous)))
            .allowsHitTesting(false)
    }
}

struct SeeSayLiquidSand: View {
    var strength: CGFloat = 1
    var role: LiquidSandRenderer.Role = .panel
    @Environment(\.colorScheme) private var scheme
    @Environment(\.seeSayMaterialSceneSize) private var sceneSize
    var body: some View {
        GeometryReader { geometry in
            let origin = geometry.frame(in:.named("SeeSayMaterialStage")).origin
            SeeSayMaterialTimeline { time in
                Canvas { context,size in
                    context.withCGContext {
                        LiquidSandRenderer.draw(in:$0,size:size,time:time,night:scheme == .dark,
                                                strength:strength,role:role,origin:origin,sceneSize:sceneSize)
                    }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct SeeSayModeSelector: View {
    @Binding var isAgent: Bool
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var focusedMode: Bool?
    @Namespace private var selection

    var body: some View {
        HStack(spacing: 0) {
            choice("即时问答", symbol: "text.bubble", agent: false)
            choice("Agent 协同", symbol: "square.stack.3d.up", agent: true)
        }
        .padding(3)
        .background {
            Capsule().fill(LinearGradient(colors: [SeeSayTheme.surface, SeeSayTheme.modeTray], startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(SeeSayStarfield(density: 0.00050).clipShape(Capsule()))
                .overlay(Capsule().strokeBorder(SeeSayTheme.edge, lineWidth: 0.8))
                .allowsHitTesting(false)
        }
        .shadow(color: .black.opacity(scheme == .dark ? 0.16 : 0.12), radius: 6, y: 3)
        .animation(reduceMotion ? nil : .spring(response: 0.30, dampingFraction: 0.86), value: isAgent)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("处理模式")
    }

    private func choice(_ title: String, symbol: String, agent: Bool) -> some View {
        Button { isAgent = agent } label: {
            Label(title, systemImage: symbol)
                .font(.system(size: 11, weight: isAgent == agent ? .semibold : .medium))
                .foregroundStyle(isAgent == agent ? (scheme == .dark ? SeeSayTheme.modeNightSelectedInk : SeeSayTheme.modeSelectedInk) : SeeSayTheme.modeRestingInk)
                .frame(width: 105, height: 28)
                .background {
                    if isAgent == agent {
                        Capsule().fill(SeeSayTheme.modeWhite)
                            .shadow(color: .black.opacity(0.12), radius: 3, y: 2)
                            .matchedGeometryEffect(id: "modeSelection", in: selection)
                    }
                }
                .contentShape(Capsule())
                .overlay(Capsule().strokeBorder(focusedMode == agent ? SeeSayTheme.focus : .clear, lineWidth: 2))
        }
        .buttonStyle(AuroraPressStyle())
        .focused($focusedMode, equals: agent)
        .accessibilityAddTraits(isAgent == agent ? .isSelected : [])
        .accessibilityIdentifier(agent ? "agentMode" : "answerMode")
    }
}

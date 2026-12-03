import SwiftUI

/// The 88-point brand is an overlay inside reserved space, never a ZStack sizing child.
struct InputBarFrame<Content: View, Brand: View>: View {
    let width: CGFloat
    let hasAttachments: Bool
    @ViewBuilder let content: () -> Content
    @ViewBuilder let brand: () -> Brand
    var body: some View {
        ZStack(alignment: .top) {
            AuroraInputSurface(height: 54).padding(.top, 17)
            content().padding(.top, 17)
        }
        .frame(width: width, height: hasAttachments ? 181 : 88, alignment: .top)
        .overlay(alignment: .top) { brand() }
    }
}

struct FloatingRelief: ViewModifier {
    var strength: Double = 1
    func body(content: Content) -> some View {
        content
            .shadow(color: .black.opacity(0.25 * strength), radius: 9, x: 0, y: 7)
            .shadow(color: .black.opacity(0.13 * strength), radius: 2, x: 0, y: 2)
            .shadow(color: .white.opacity(0.35), radius: 0.8, x: 0, y: -0.5)
    }
}
extension View {
    func floatingRelief(_ strength: Double = 1) -> some View { modifier(FloatingRelief(strength: strength)) }
}

struct CapabilityCaption: View {
    var body: some View {
        Text("截图提问｜智能语音｜双语翻译｜文档解析｜代码修正")
            .font(.system(size: 11, weight: .medium)).lineLimit(1)
            .foregroundStyle(SeeSayTheme.accent)
            .padding(.horizontal, 18).padding(.vertical, 8)
            .background(LinearGradient(colors: [SeeSayTheme.surface, SeeSayTheme.tint, SeeSayTheme.well], startPoint: .topLeading, endPoint: .bottomTrailing), in: Capsule())
            .overlay(Capsule().strokeBorder(SeeSayTheme.edge, lineWidth: 0.8))
            .floatingRelief(1.15)
            .help("支持截图提问、智能语音、双语翻译、文档解析和代码修正。此处为功能说明。")
            .accessibilityLabel("支持功能，截图提问、智能语音、双语翻译、文档解析、代码修正")
    }
}

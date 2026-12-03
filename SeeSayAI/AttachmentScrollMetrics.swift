import Foundation

enum AttachmentScrollMetrics {
    static func contentWidth(count: Int) -> CGFloat {
        guard count > 0 else { return 0 }
        return CGFloat(count) * 76 + CGFloat(count - 1) * 8 + 8
    }
    static func clamp(_ proposed: CGFloat, count: Int, viewport: CGFloat) -> CGFloat {
        guard proposed.isFinite, viewport.isFinite, viewport > 0 else { return 0 }
        return min(max(0, proposed), max(0, contentWidth(count: count) - viewport))
    }
}

import SwiftUI

struct AttachmentTypeIcon: View {
    let type: AttachmentFileType
    private var tint: Color {
        let hex = type.family.colorHex
        return Color(red: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255, blue: Double(hex & 255) / 255)
    }
    var body: some View {
        GeometryReader { geometry in
            let large = geometry.size.height > 80
            ZStack {
                RoundedRectangle(cornerRadius: large ? 16 : 7, style: .continuous)
                    .fill(LinearGradient(colors: [tint.opacity(0.07), tint.opacity(0.20)], startPoint: .topLeading, endPoint: .bottomTrailing))
                HStack(spacing: large ? 12 : 5) {
                    Image(systemName: type.family.symbol).resizable().scaledToFit()
                        .frame(width: large ? 48 : 22, height: large ? 48 : 22).fontWeight(.light)
                    VStack(alignment: .leading, spacing: large ? 5 : 2) {
                        Text(type.badge).font(.system(size: large ? 18 : 8, weight: .bold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.65)
                        if large { Text(type.family.label).font(.system(size: 12, weight: .medium)) }
                    }
                }.padding(.horizontal, large ? 22 : 5).foregroundStyle(tint)
            }
        }
        .accessibilityLabel(type.family.label + " · " + type.badge)
    }
}

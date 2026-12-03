import SwiftUI

private struct AttachmentActivationDeadlineKey: EnvironmentKey {
    static let defaultValue = 0.0
}

extension EnvironmentValues {
    var attachmentActivationDeadline: Double {
        get { self[AttachmentActivationDeadlineKey.self] }
        set { self[AttachmentActivationDeadlineKey.self] = newValue }
    }
}

private struct CarouselOffsetKey: PreferenceKey {
    static var defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

struct AttachmentCarousel<Item: Identifiable, Card: View>: View {

    let items: [Item]
    let label: String
    let card: (Item) -> Card

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var offset: CGFloat = 0
    @State private var blockActivationUntil = 0.0

    private var contentWidth: CGFloat {
        AttachmentScrollMetrics.contentWidth(count: items.count)
    }

    var body: some View {
        GeometryReader { geometry in
            let overflow = contentWidth > geometry.size.width + 1
            let viewport = max(1, geometry.size.width - (overflow ? 42 : 0))
            let maximum = max(0, contentWidth - viewport)

            ScrollViewReader { proxy in
                HStack(spacing: 3) {

                    if overflow {
                        arrow(
                            "chevron.left",
                            forward: false,
                            disabled: offset <= 1
                        ) {
                            move(forward: false, viewport: viewport, proxy: proxy)
                        }
                    }

                    ScrollView(.horizontal, showsIndicators: true) {
                        HStack(spacing: 8) {
                            ForEach(items) { item in
                                card(item)
                                    .frame(width: 76, height: 82)
                                    .environment(
                                        \.attachmentActivationDeadline,
                                        blockActivationUntil
                                    )
                                    .id(item.id)
                            }
                        }
                        .padding(.horizontal, 4)
                        .padding(.top, 5)
                        .padding(.bottom, 12)
                        .background {
                            GeometryReader { contentGeometry in
                                Color.clear.preference(
                                    key: CarouselOffsetKey.self,
                                    value: contentGeometry.frame(
                                        in: .named("attachment-carousel-scroll")
                                    ).minX
                                )
                            }
                        }
                    }
                    .coordinateSpace(name: "attachment-carousel-scroll")
                    .onPreferenceChange(CarouselOffsetKey.self) { minX in
                        offset = min(max(0, -minX), maximum)
                    }
                    .simultaneousGesture(
                        DragGesture(minimumDistance: 5)
                            .onChanged { _ in
                                blockActivationUntil =
                                    Date.timeIntervalSinceReferenceDate + 0.25
                            }
                            .onEnded { _ in
                                blockActivationUntil =
                                    Date.timeIntervalSinceReferenceDate + 0.18
                            }
                    )
                    .accessibilityLabel(label)

                    if overflow {
                        arrow(
                            "chevron.right",
                            forward: true,
                            disabled: offset >= maximum - 1
                        ) {
                            move(forward: true, viewport: viewport, proxy: proxy)
                        }
                    }
                }
                .onChange(of: items.map(\.id)) { old, new in
                    if new.count > old.count, let last = new.last {
                        performScroll {
                            proxy.scrollTo(last, anchor: .trailing)
                        }
                    } else if offset > maximum + 1 {
                        if let last = new.last {
                            proxy.scrollTo(last, anchor: .trailing)
                        } else {
                            offset = 0
                        }
                    }
                }
            }
        }
        .frame(height: 102)
    }

    private func arrow(
        _ symbol: String,
        forward: Bool,
        disabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(
                    Color(red: 0.12, green: 0.38, blue: 0.30)
                )
                .frame(width: 18, height: 28)
                .background(SeeSayTheme.surface, in: Capsule())
        }
        .buttonStyle(AuroraPressStyle())
        .disabled(disabled)
        .accessibilityLabel(
            label + (forward ? "：向右查看" : "：向左查看")
        )
    }

    private func move(
        forward: Bool,
        viewport: CGFloat,
        proxy: ScrollViewProxy
    ) {
        guard !items.isEmpty else { return }

        let maximum = max(0, contentWidth - viewport)
        let step = max(84, viewport - 84)

        let requested = offset + (forward ? step : -step)
        let target = AttachmentScrollMetrics.clamp(
            requested,
            count: items.count,
            viewport: viewport
        )

        performScroll {
            if target >= maximum - 1, let last = items.last {
                proxy.scrollTo(last.id, anchor: .trailing)
            } else if target <= 1, let first = items.first {
                proxy.scrollTo(first.id, anchor: .leading)
            } else {
                let index = min(
                    items.count - 1,
                    max(0, Int(target / 84))
                )
                proxy.scrollTo(items[index].id, anchor: .leading)
            }
        }
    }

    private func performScroll(_ action: () -> Void) {
        if reduceMotion {
            action()
        } else {
            withAnimation(.easeOut(duration: 0.20)) {
                action()
            }
        }
    }
}

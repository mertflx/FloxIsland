import SwiftUI

enum IslandStyle {
    static let press = Animation.spring(response: 0.26, dampingFraction: 0.62)
    static let select = Animation.spring(response: 0.34, dampingFraction: 0.8)
    static let hover = Animation.easeOut(duration: 0.14)
    static let cardRadius: CGFloat = 14
    // The dark-mode system colors: secondary label and secondary background.
    static let secondary = Color(red: 0.922, green: 0.922, blue: 0.961).opacity(0.6)
    static let card = Color(red: 0.11, green: 0.11, blue: 0.118)
}

struct IslandControlSurface: ViewModifier {
    var active = false
    var highlighted = false

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .background(.white.opacity((active ? 0.2 : 0.1) + (highlighted ? 0.07 : 0)), in: Capsule())
            .contentShape(Capsule())
    }
}

struct IslandButtonStyle: ButtonStyle {
    var active = false
    var bare = false
    var tint: Color?

    func makeBody(configuration: Configuration) -> some View {
        IslandButtonBody(configuration: configuration, style: self)
    }
}

private struct IslandButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let style: IslandButtonStyle
    @ViewState private var hovering = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        surface
            .opacity(enabled ? (configuration.isPressed ? 0.75 : 1) : 0.4)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.95 : 1)
            .animation(IslandStyle.press, value: configuration.isPressed)
            .animation(IslandStyle.hover, value: hovering)
            .onHover { hovering = $0 }
    }

    @ViewBuilder private var surface: some View {
        let highlighted = hovering && enabled
        if style.bare {
            configuration.label.contentShape(Rectangle())
        } else {
            let label = configuration.label.font(.system(size: 12, weight: .semibold)).frame(minWidth: 14, minHeight: 16)
            if let tint = style.tint {
                label.foregroundStyle(tint)
                    .padding(.horizontal, 11).padding(.vertical, 7)
                    .background(tint.opacity(highlighted ? 0.32 : 0.22), in: Capsule())
                    .contentShape(Capsule())
            } else {
                label.foregroundStyle(.white.opacity(0.92))
                    .modifier(IslandControlSurface(active: style.active, highlighted: highlighted))
            }
        }
    }
}

// A round button like the ones in Apple's timer.
struct IslandRoundButton: View {
    let icon: String
    let label: String
    var tint = Color.white
    var size: CGFloat = 44
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: size * 0.38, weight: .semibold)).foregroundStyle(tint)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: size, height: size)
                .background(tint.opacity(0.2), in: Circle())
        }
        .buttonStyle(IslandButtonStyle(bare: true))
        .accessibilityLabel(label)
        .help(label)
    }
}

struct IslandCard<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10, content: content)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(IslandStyle.card, in: RoundedRectangle(cornerRadius: IslandStyle.cardRadius, style: .continuous))
    }
}

struct IslandSeparator: View {
    var body: some View { Rectangle().fill(.white.opacity(0.09)).frame(height: 1).padding(.trailing, -12) }
}

struct IslandSectionTitle: View {
    let text: String

    var body: some View {
        Text(text).font(.system(size: 12, weight: .semibold)).foregroundStyle(IslandStyle.secondary)
            .padding(.leading, 12).padding(.top, 6).padding(.bottom, -6)
            .accessibilityAddTraits(.isHeader)
    }
}

struct IslandSearchField: View {
    let prompt: String
    @Binding var text: String

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(IslandStyle.secondary).accessibilityHidden(true)
            TextField(prompt, text: $text).textFieldStyle(.plain)
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(IslandStyle.secondary)
                }
                .buttonStyle(IslandButtonStyle(bare: true)).accessibilityLabel("Aramayı temizle")
            }
        }
        .font(.system(size: 12))
        .modifier(IslandControlSurface())
    }
}

struct IslandToast: View {
    let text: String
    let success: Bool

    var body: some View {
        Label {
            Text(text)
        } icon: {
            Image(systemName: success ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .foregroundStyle(success ? .green : .orange)
        }
        .font(.system(size: 12, weight: .semibold))
        .padding(.horizontal, 13).padding(.vertical, 8)
        .background(Color(white: 0.2), in: Capsule())
        .shadow(color: .black.opacity(0.4), radius: 8, y: 3)
        .transition(.move(edge: .bottom).combined(with: .islandItem))
        .allowsHitTesting(false)
    }
}

// The filled slider from Control Center. The whole bar can be dragged.
struct IslandSlider: View {
    let icon: String
    let label: String
    let value: Double
    let range: ClosedRange<Double>
    let change: (Double) -> Void
    let commit: (Double) -> Void
    @ViewState private var dragging = false

    var body: some View {
        let span = max(0.0001, range.upperBound - range.lowerBound)
        let fraction = min(1, max(0, (value - range.lowerBound) / span))
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Rectangle().fill(.white.opacity(0.14))
                Rectangle().fill(.white).frame(width: geometry.size.width * fraction)
                Image(systemName: icon).font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(geometry.size.width * fraction > 30 ? Color.black.opacity(0.6) : .white.opacity(0.7))
                    .padding(.leading, 10)
            }
            .clipShape(Capsule())
            .contentShape(Capsule())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { drag in
                    dragging = true
                    change(range.lowerBound + span * min(1, max(0, drag.location.x / max(1, geometry.size.width))))
                }
                .onEnded { drag in
                    dragging = false
                    commit(range.lowerBound + span * min(1, max(0, drag.location.x / max(1, geometry.size.width))))
                })
        }
        .frame(height: 28)
        .scaleEffect(y: dragging ? 1.12 : 1)
        .animation(IslandStyle.press, value: dragging)
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue(value.formatted(.percent.precision(.fractionLength(0))))
        .accessibilityAdjustableAction { direction in
            commit(min(range.upperBound, max(range.lowerBound, value + span * (direction == .increment ? 0.05 : -0.05))))
        }
    }
}

extension View {
    // Fades out at the bottom edge.
    func islandScroll() -> some View {
        scrollIndicators(.hidden)
            .mask {
                VStack(spacing: 0) {
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 16)
                }
            }
    }
}

struct IslandRing: View {
    let fraction: Double
    let color: Color
    var width: CGFloat = 5

    var body: some View {
        ZStack {
            Circle().stroke(color.opacity(0.22), lineWidth: width)
            Circle().trim(from: 0, to: min(1, max(0, fraction)))
                .stroke(color, style: StrokeStyle(lineWidth: width, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .padding(width / 2)
        .animation(.spring(response: 0.6, dampingFraction: 0.85), value: fraction)
    }
}

struct IslandSegment<Value: Hashable>: View {
    let options: [(value: Value, title: String, icon: String)]
    let selection: Value
    let select: (Value) -> Void
    @Namespace private var pill

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.value) { option in
                Button { withAnimation(IslandStyle.select) { select(option.value) } } label: {
                    Label(option.title, systemImage: option.icon).lineLimit(1)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(option.value == selection ? 1 : 0.6))
                        .padding(.horizontal, 12).frame(height: 26)
                        .background {
                            if option.value == selection {
                                Capsule().fill(.white.opacity(0.2)).matchedGeometryEffect(id: "pill", in: pill)
                            }
                        }
                }
                .buttonStyle(IslandButtonStyle(bare: true))
                .accessibilityAddTraits(option.value == selection ? .isSelected : [])
            }
        }
        .padding(2)
        .background(.white.opacity(0.08), in: Capsule())
    }
}

struct IslandMenu<Items: View>: View {
    var icon: String? = nil
    let title: String
    var wide = false
    @ViewBuilder let items: () -> Items
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Menu(content: items) {
            if let icon {
                if wide { Label(title, systemImage: icon) }
                else { Image(systemName: icon) }
            } else {
                Text(title)
            }
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .font(.system(size: 12, weight: .semibold))
        .foregroundStyle(.white.opacity(enabled ? 0.92 : 0.34))
        .fixedSize(horizontal: !wide, vertical: false)
        .frame(maxWidth: wide ? .infinity : nil, alignment: .leading)
        .padding(.trailing, wide || icon == nil ? 18 : 0)
        .overlay(alignment: .trailing) {
            if wide || icon == nil {
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.white.opacity(0.50))
                    .allowsHitTesting(false)
            }
        }
        .modifier(IslandControlSurface())
        .accessibilityLabel(title)
    }
}

struct IslandOptionLabel: View {
    let title: String
    let selected: Bool

    var body: some View {
        Label(title, systemImage: selected ? "checkmark" : "circle")
    }
}

struct IslandToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            HStack {
                configuration.label.font(.system(size: 13))
                Spacer(minLength: 8)
                Capsule().fill(configuration.isOn ? Color.green : .white.opacity(0.18))
                    .frame(width: 36, height: 22)
                    .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                        Circle().fill(.white).padding(2).shadow(color: .black.opacity(0.25), radius: 1.5, y: 1)
                    }
                    .animation(IslandStyle.select, value: configuration.isOn)
            }
        }
        .buttonStyle(IslandButtonStyle(bare: true))
        .accessibilityValue(configuration.isOn ? "Açık" : "Kapalı")
    }
}

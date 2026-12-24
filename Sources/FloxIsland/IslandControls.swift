import SwiftUI

struct IslandControlSurface: ViewModifier {
    var active = false
    var pressed = false

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(.white.opacity(pressed ? 0.20 : active ? 0.14 : 0.075),
                        in: RoundedRectangle(cornerRadius: 9))
            .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(.white.opacity(active ? 0.13 : 0.075)) }
            .contentShape(Rectangle())
    }
}

struct IslandButtonStyle: ButtonStyle {
    var active = false
    var bare = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        if bare {
            configuration.label
                .opacity(enabled ? (configuration.isPressed ? 0.58 : 1) : 0.4)
                .contentShape(Rectangle())
        } else {
            configuration.label.font(.system(size: 12, weight: .medium))
                .frame(minWidth: 14, minHeight: 16)
                .foregroundStyle(.white.opacity(enabled ? 0.9 : 0.34))
                .modifier(IslandControlSurface(active: active, pressed: configuration.isPressed))
        }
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
        .font(.system(size: 12, weight: .medium))
        .foregroundStyle(.white.opacity(enabled ? 0.9 : 0.34))
        .fixedSize(horizontal: !wide, vertical: false)
        .frame(maxWidth: wide ? .infinity : nil, alignment: .leading)
        .padding(.trailing, wide || icon == nil ? 18 : 0)
        .overlay(alignment: .trailing) {
            if wide || icon == nil {
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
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
                Capsule().fill(.white.opacity(configuration.isOn ? 0.33 : 0.12))
                    .frame(width: 32, height: 18)
                    .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                        Circle().fill(.white.opacity(configuration.isOn ? 1 : 0.56))
                            .padding(3)
                    }
            }
        }
        .buttonStyle(IslandButtonStyle(bare: true))
        .accessibilityValue(configuration.isOn ? "Açık" : "Kapalı")
    }
}

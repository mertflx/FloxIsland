import AppKit
import SwiftUI

@MainActor
final class IslandPreferences: ObservableObject {
    enum NoteFont: String, CaseIterable {
        case system, serif, monospaced

        var title: String {
            switch self {
            case .system: "Sistem"
            case .serif: "Serif"
            case .monospaced: "Eş aralıklı"
            }
        }

        func font(size: Double) -> NSFont {
            switch self {
            case .system: .systemFont(ofSize: size)
            case .serif: NSFont(name: "NewYork-Regular", size: size) ?? NSFont(name: "Georgia", size: size) ?? .systemFont(ofSize: size)
            case .monospaced: .monospacedSystemFont(ofSize: size, weight: .regular)
            }
        }
    }

    static let defaultNoteSize: Double = 16
    static let noteSizeRange = 12.0...26.0
    static let noteSpacingRange = 0.0...8.0

    @Published var noteSize: Double {
        didSet { defaults.set(noteSize, forKey: "noteFontSize") }
    }
    @Published var noteFont: NoteFont {
        didSet { defaults.set(noteFont.rawValue, forKey: "noteFont") }
    }
    @Published var noteSpacing: Double {
        didSet { defaults.set(noteSpacing, forKey: "noteLineSpacing") }
    }

    @Published var sideArtwork: Bool { didSet { defaults.set(sideArtwork, forKey: "sideArtwork") } }
    @Published var powerAlerts: Bool { didSet { defaults.set(powerAlerts, forKey: "powerAlerts") } }
    @Published var deviceAlerts: Bool { didSet { defaults.set(deviceAlerts, forKey: "deviceAlerts") } }
    @Published var usageAlerts: Bool { didSet { defaults.set(usageAlerts, forKey: "usageAlerts") } }
    @Published var volumeHUD: Bool { didSet { defaults.set(volumeHUD, forKey: "volumeHUD") } }
    @Published var downloadAlerts: Bool { didSet { defaults.set(downloadAlerts, forKey: "downloadAlerts") } }
    @Published var trackAlerts: Bool { didSet { defaults.set(trackAlerts, forKey: "trackAlerts") } }
    @Published var unlockAlerts: Bool { didSet { defaults.set(unlockAlerts, forKey: "unlockAlerts") } }
    @Published var replaceSystemHUD: Bool { didSet { defaults.set(replaceSystemHUD, forKey: "replaceSystemHUD") } }
    @Published var panelHotKey: HotKeyChoice { didSet { defaults.set(panelHotKey.rawValue, forKey: "panelHotKey") } }
    @Published var clipboardHotKey: HotKeyChoice { didSet { defaults.set(clipboardHotKey.rawValue, forKey: "clipboardHotKey") } }
    @Published var hotKeyError: String?

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let size = (defaults.object(forKey: "noteFontSize") as? NSNumber)?.doubleValue
        let spacing = defaults.double(forKey: "noteLineSpacing")
        noteSize = size.flatMap { Self.noteSizeRange.contains($0) ? $0 : nil } ?? Self.defaultNoteSize
        noteFont = defaults.string(forKey: "noteFont").flatMap(NoteFont.init(rawValue:)) ?? .system
        noteSpacing = Self.noteSpacingRange.contains(spacing) ? spacing : 0
        func flag(_ key: String, _ standard: Bool) -> Bool { defaults.object(forKey: key) as? Bool ?? standard }
        func hotKey(_ key: String) -> HotKeyChoice { defaults.string(forKey: key).flatMap(HotKeyChoice.init(rawValue:)) ?? .option }
        sideArtwork = flag("sideArtwork", true)
        powerAlerts = flag("powerAlerts", true)
        deviceAlerts = flag("deviceAlerts", true)
        usageAlerts = flag("usageAlerts", true)
        volumeHUD = flag("volumeHUD", true)
        downloadAlerts = flag("downloadAlerts", true)
        trackAlerts = flag("trackAlerts", true)
        unlockAlerts = flag("unlockAlerts", true)
        replaceSystemHUD = flag("replaceSystemHUD", false)
        panelHotKey = hotKey("panelHotKey")
        clipboardHotKey = hotKey("clipboardHotKey")
    }

    func resetNotes() {
        noteSize = Self.defaultNoteSize
        noteFont = .system
        noteSpacing = 0
    }
}

@MainActor
final class ClaudeHookSetting: ObservableObject {
    @Published private(set) var enabled = ClaudeHooks.isInstalled()
    @Published private(set) var error: String?

    func refresh() { enabled = ClaudeHooks.isInstalled() }

    func setEnabled(_ value: Bool) {
        do {
            guard let executable = Bundle.main.executablePath else { return }
            try ClaudeHooks.setInstalled(value, executable: executable)
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
        refresh()
    }
}

struct IslandSettingsView: View {
    @ObservedObject var preferences: IslandPreferences
    @ObservedObject var loginItem: LoginItem
    @ObservedObject var claude: ClaudeHookSetting

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            IslandCard {
                Toggle("Oturum açınca Flox Island’ı başlat", isOn: Binding(
                    get: { loginItem.enabled }, set: loginItem.setEnabled
                ))
                if loginItem.status == .requiresApproval {
                    IslandMessage(text: "macOS, oturum açma öğesini onaylamanı bekliyor.")
                    Button("Oturum açma öğelerini aç", action: loginItem.openSettings)
                        .buttonStyle(IslandButtonStyle())
                }
                if let error = loginItem.error { IslandMessage(text: error) }
                IslandSeparator()
                Toggle("Müzik çalarken çentiğin yanında göster", isOn: $preferences.sideArtwork)
            }
            section("Genel kısayollar")
            IslandCard {
                hotKeyMenu("Paneli aç", key: "Space", selection: $preferences.panelHotKey)
                IslandSeparator()
                hotKeyMenu("Panoyu aç", key: "V", selection: $preferences.clipboardHotKey)
                if let error = preferences.hotKeyError { IslandMessage(text: error) }
            }
            section("Bildirimler")
            IslandCard {
                Toggle("Şarkı değişince tanıt", isOn: $preferences.trackAlerts)
                IslandSeparator()
                Toggle("Kilit açılma animasyonu", isOn: $preferences.unlockAlerts)
                IslandSeparator()
                Toggle("Şarj ve düşük pil", isOn: $preferences.powerAlerts)
                IslandSeparator()
                Toggle("Bluetooth kulaklık bağlantısı", isOn: $preferences.deviceAlerts)
                IslandSeparator()
                Toggle("İndirme ilerlemesi", isOn: $preferences.downloadAlerts)
                IslandSeparator()
                Toggle("Claude ve Codex limiti dolmaya yaklaşınca", isOn: $preferences.usageAlerts)
            }
            section("Claude Code")
            IslandCard {
                Toggle("İş bitince veya yanıt beklerken haber ver", isOn: Binding(get: { claude.enabled }, set: claude.setEnabled))
                IslandMessage(text: "Açınca ~/.claude/settings.json dosyasına iki kanca ekler, kapatınca siler.")
                if let error = claude.error { IslandMessage(text: error) }
            }
            section("Ses ve parlaklık")
            IslandCard {
                Toggle("Ses düzeyi göstergesi", isOn: $preferences.volumeHUD)
                IslandSeparator()
                Toggle("macOS göstergesinin yerini al", isOn: Binding(
                    get: { preferences.replaceSystemHUD },
                    set: { enabled in
                        preferences.replaceSystemHUD = enabled
                        if enabled, !MediaKeys.trusted { MediaKeys.requestTrust() }
                    }
                ))
                if preferences.replaceSystemHUD, !MediaKeys.trusted {
                    IslandMessage(text: "Sistem Ayarları → Gizlilik ve Güvenlik → Erişilebilirlik bölümünde Flox Island’a izin ver.")
                }
            }
            section("Notlar")
            IslandCard {
                HStack {
                    Text("Yazı tipi").font(.system(size: 13))
                    Spacer()
                    IslandMenu(title: preferences.noteFont.title) {
                        ForEach(IslandPreferences.NoteFont.allCases, id: \.self) { font in
                            Button {
                                preferences.noteFont = font
                            } label: {
                                IslandOptionLabel(title: font.title, selected: font == preferences.noteFont)
                            }
                        }
                    }
                }
                IslandSeparator()
                adjustable("Not puntosu", value: $preferences.noteSize, range: IslandPreferences.noteSizeRange, suffix: " pt")
                IslandSeparator()
                adjustable("Satır aralığı", value: $preferences.noteSpacing, range: IslandPreferences.noteSpacingRange, suffix: " pt")
                IslandSeparator()
                Text("Not yaz…")
                    .font(Font(preferences.noteFont.font(size: preferences.noteSize)))
                    .lineSpacing(preferences.noteSpacing)
                    .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
                    .accessibilityLabel("Not yazı tipi önizlemesi")
            }
            Button("Not ayarlarını sıfırla", action: preferences.resetNotes)
                .buttonStyle(IslandButtonStyle())
        }
        .toggleStyle(IslandToggleStyle())
        .onAppear { loginItem.refresh(); claude.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            loginItem.refresh()
        }
    }

    private func section(_ title: String) -> some View { IslandSectionTitle(text: title) }

    private func hotKeyMenu(_ label: String, key: String, selection: Binding<HotKeyChoice>) -> some View {
        HStack {
            Text(label).font(.system(size: 13))
            Spacer()
            IslandMenu(title: selection.wrappedValue.title(key: key)) {
                ForEach(HotKeyChoice.allCases, id: \.self) { choice in
                    Button { selection.wrappedValue = choice } label: {
                        IslandOptionLabel(title: choice.title(key: key), selected: choice == selection.wrappedValue)
                    }
                }
            }
        }
    }

    private func adjustable(_ label: String, value: Binding<Double>, range: ClosedRange<Double>, suffix: String) -> some View {
        HStack(spacing: 8) {
            Text(label).font(.system(size: 13))
            Spacer()
            Button {
                value.wrappedValue = max(range.lowerBound, value.wrappedValue - 1)
            } label: {
                Image(systemName: "minus").accessibilityLabel("\(label) azalt")
            }
            .disabled(value.wrappedValue <= range.lowerBound)
            Text(value.wrappedValue.formatted(.number.precision(.fractionLength(0))) + suffix)
                .monospacedDigit().font(.system(size: 12)).frame(minWidth: 42)
            Button {
                value.wrappedValue = min(range.upperBound, value.wrappedValue + 1)
            } label: {
                Image(systemName: "plus").accessibilityLabel("\(label) artır")
            }
            .disabled(value.wrappedValue >= range.upperBound)
        }
        .buttonStyle(IslandButtonStyle())
    }
}

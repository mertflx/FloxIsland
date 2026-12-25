import SwiftUI

struct DisplayView: View {
    @ObservedObject var display: DisplayControls
    @ViewState private var showingVirtualScreen: Bool = false
    @ViewState private var details: Bool = false
    @ViewState private var confirmEDID = false
    @ViewState private var resetEDID = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                IslandMenu(icon: "display", title: display.devices.first(where: { $0.id == display.selected })?.name ?? "Ekran seç", wide: true) {
                    ForEach(display.devices) { device in
                        Button { display.choose(device.id) } label: {
                            IslandOptionLabel(title: device.name, selected: device.id == display.selected)
                        }
                    }
                }
                .disabled(display.devices.isEmpty)
                if display.busy { ProgressView().controlSize(.small) }
                Button { Task { await display.refresh() } } label: {
                    Image(systemName: "arrow.clockwise").accessibilityLabel("Ekran bilgilerini yenile")
                }
                .buttonStyle(IslandButtonStyle()).disabled(display.busy)
            }

            if let error = display.error { IslandMessage(text: error) }
            if display.selected == nil {
                if !display.busy { IslandMessage(text: "Bağlı ekran bulunamadı.") }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        if !display.modes.isEmpty {
                            Text("Çözünürlük ve Hz").font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(IslandStyle.secondary)
                            IslandMenu(icon: "aspectratio", title: display.modes.first(where: \.current)?.title ?? "Çözünürlük seç", wide: true) {
                                ForEach(display.modes) { mode in
                                    Button { Task { await display.changeMode(mode) } } label: {
                                        IslandOptionLabel(title: mode.title, selected: mode.current)
                                    }
                                }
                            }
                        }
                        ForEach(display.levels) { level in
                            DisplaySlider(level: level) { value in
                                await display.changeLevel(level.id, value: value)
                            }
                        }
                        if let automatic = display.automaticBrightness {
                            Toggle("Otomatik parlaklık", isOn: Binding(get: { automatic }, set: { enabled in
                                Task { await display.setAutomaticBrightness(enabled) }
                            }))
                            .toggleStyle(IslandToggleStyle())
                        }
                        Button {
                            withAnimation(IslandMotion.page) { details.toggle() }
                        } label: {
                            HStack {
                                Text("Gelişmiş ekran ayarları")
                                Spacer()
                                Image(systemName: "chevron.down").rotationEffect(.degrees(details ? 180 : 0))
                            }
                        }
                        .buttonStyle(IslandButtonStyle(active: details))
                        .accessibilityValue(details ? "Açık" : "Kapalı")
                        if details { advanced.padding(.top, 5).transition(.islandPage) }
                    }
                    .disabled(display.busy)
                }
                .islandScroll()
            }
        }
        .confirmationDialog("HiDPI sanal ekran oluşturulsun mu?", isPresented: $showingVirtualScreen) {
            Button("Sanal ekran oluştur") { Task { await display.createVirtualScreen() } }
        }
        .confirmationDialog("Bu işlem harici ekranın görüntüsünü geçici olarak kesebilir.", isPresented: $confirmEDID) {
            Button(resetEDID ? "Fabrika EDID’sine dön" : "Dosya seç") {
                if resetEDID { Task { await display.resetEDID() } }
                else { display.selectAndApplyEDID() }
            }
        }
    }

    private var advanced: some View {
        VStack(alignment: .leading, spacing: 9) {
            if !display.profiles.isEmpty {
                IslandMenu(icon: "circle.lefthalf.filled", title: display.currentProfile?.deletingPathExtension().lastPathComponent ?? "ICC renk profili", wide: true) {
                    Button("Fabrika profili") { Task { await display.changeProfile(nil) } }
                    ForEach(display.profiles, id: \.self) { profile in
                        Button { Task { await display.changeProfile(profile) } } label: {
                            IslandOptionLabel(title: profile.deletingPathExtension().lastPathComponent, selected: profile == display.currentProfile)
                        }
                    }
                }
            }

            externalMonitor
            if let angle = display.rotation {
                IslandMenu(icon: "rotate.right", title: "Döndürme · \(angle)°", wide: true) {
                    ForEach([0, 90, 180, 270], id: \.self) { degrees in
                        Button { Task { await display.setRotation(degrees) } } label: {
                            IslandOptionLabel(title: "\(degrees)°", selected: angle == degrees)
                        }
                    }
                }
            }
            presentation
            HStack {
                Button("Sanal ekran oluştur…") { showingVirtualScreen = true }
                if let selected = display.selected, display.virtualIDs.contains(selected) {
                    Button("Sanal ekranı kapat") { Task { await display.closeVirtualScreen(selected) } }
                }
            }
            .buttonStyle(IslandButtonStyle())
            if let active = display.hdr {
                Toggle("HDR", isOn: Binding(get: { active }, set: { value in Task { await display.setHDR(value) } }))
                    .toggleStyle(IslandToggleStyle())
            }
            if let id = display.selected, let extendedRange = display.extendedRange, extendedRange > 1.15 {
                Toggle("Ek parlaklık (EDR)", isOn: Binding(get: { display.boosted.contains(id) }, set: display.setBoosted))
                    .toggleStyle(IslandToggleStyle())
            }
            if display.canOverrideEDID {
                IslandMenu(icon: "display.2", title: "Harici ekran EDID", wide: true) {
                    Button("Geçici EDID uygula…") { resetEDID = false; confirmEDID = true }
                    Button("Fabrika EDID’sine dön…") { resetEDID = true; confirmEDID = true }
                }
            }
            HStack {
                Button("Bağlantı bilgisi") { Task { await display.inspectConnection() } }
                Button("macOS Ekran Ayarları", action: display.openSystemDisplaySettings)
            }
            .buttonStyle(IslandButtonStyle())
            if let info = display.details {
                Text(info).font(.system(size: 10, design: .monospaced)).textSelection(.enabled)
            }
        }
    }

    @ViewBuilder private var externalMonitor: some View {
        if let current = display.ddcInput {
            let sources = [(15, "DisplayPort 1"), (16, "DisplayPort 2"), (17, "HDMI 1"),
                           (18, "HDMI 2"), (27, "USB-C")]
            IslandMenu(icon: "rectangle.connected.to.line.below", title: sources.first { $0.0 == current }?.1 ?? "Giriş \(current)", wide: true) {
                ForEach(sources, id: \.0) { code, name in
                    Button { Task { await display.setHardware("input", value: code) } } label: {
                        IslandOptionLabel(title: name, selected: current == code)
                    }
                }
            }
        }
        if let muted = display.ddcMuted {
            Toggle("Monitör sesini kapat", isOn: Binding(get: { muted }, set: { value in
                Task { await display.setHardware("mute", value: value ? 1 : 2) }
            })).toggleStyle(IslandToggleStyle())
        }
    }

    @ViewBuilder private var presentation: some View {
        let otherScreens = display.devices.filter { $0.id != display.selected }
        if !otherScreens.isEmpty || display.mirrored {
            IslandMenu(icon: "rectangle.on.rectangle", title: "Ekranı yansıt", wide: true) {
                ForEach(otherScreens) { target in
                    Button(target.name) { Task { await display.mirror(to: target.id) } }
                }
                if display.mirrored {
                    Button("Yansıtmayı kapat") { Task { await display.mirror(to: nil) } }
                }
            }
        }
        IslandMenu(icon: "pip", title: "Ekran önizlemesi", wide: true) {
            Button("Yüzen pencere") { Task { await display.startPreview() } }
            ForEach(otherScreens) { target in
                Button("\(target.name) ekranında göster") { Task { await display.startPreview(on: target.id) } }
            }
            if display.showingPreview { Button("Önizlemeyi kapat", action: display.stopPreview) }
        }
    }
}

private struct DisplaySlider: View {
    let level: DisplayLevel
    let commit: (Double) async -> Void
    @ViewState private var local: Double?

    private var icon: String {
        let name = level.label.lowercased(with: Locale(identifier: "tr"))
        return name.contains("ses") ? "speaker.wave.2.fill" : name.contains("kontrast") ? "circle.lefthalf.filled" : "sun.max.fill"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(level.label).fontWeight(.semibold)
                Spacer()
                Text((local ?? level.value).formatted(.percent.precision(.fractionLength(0))))
                    .monospacedDigit().foregroundStyle(IslandStyle.secondary)
            }
            .font(.system(size: 12))
            IslandSlider(icon: icon, label: level.label, value: local ?? level.value, range: level.range,
                         change: { local = $0 }) { value in
                // Hold the fill in place until the display reports its new level.
                local = value
                Task {
                    await commit(value)
                    local = nil
                }
            }
        }
        .onChange(of: level.value) { local = nil }
    }
}

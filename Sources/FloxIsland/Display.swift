import AppKit
import ColorSync
import Darwin
import Hardware
import SwiftUI

struct DisplayMode: Identifiable {
    let mode: CGDisplayMode
    let current: Bool
    var id: Int32 { mode.ioDisplayModeID }

    var title: String {
        let resolution = "\(mode.width) × \(mode.height)"
        let hidpi = mode.pixelWidth > mode.width ? " · HiDPI" : ""
        let rate = mode.refreshRate > 0 ? " · \(mode.refreshRate.formatted(.number.precision(.fractionLength(0...2)))) Hz" : ""
        return resolution + hidpi + rate
    }

    static func available(on display: CGDirectDisplayID) -> [Self] {
        let flags = [kCGDisplayShowDuplicateLowResolutionModes as String: true] as CFDictionary
        let current = CGDisplayCopyDisplayMode(display)
        var choices = (CGDisplayCopyAllDisplayModes(display, flags) as? [CGDisplayMode] ?? []).filter { $0.isUsableForDesktopGUI() }
        if let current, !choices.contains(where: { $0.ioDisplayModeID == current.ioDisplayModeID }) {
            choices.append(current)
        }
        var seen = Set<Int32>()
        return choices.filter { seen.insert($0.ioDisplayModeID).inserted }
            .map { Self(mode: $0, current: $0.ioDisplayModeID == current?.ioDisplayModeID) }
    }
}

struct DisplayDevice: Identifiable {
    let id: CGDirectDisplayID
    let name: String
    var builtIn: Bool { CGDisplayIsBuiltin(id) != 0 }

    @MainActor static func connected() -> [Self] {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success else { return [] }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetOnlineDisplayList(count, &ids, &count) == .success else { return [] }
        return ids.prefix(Int(count)).map { id in
            let name = screen(for: id)?.localizedName ?? "Ekran \(id)"
            return Self(id: id, name: name)
        }
    }

    @MainActor static func screen(for id: CGDirectDisplayID) -> NSScreen? {
        NSScreen.screens.first {
            ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == id
        }
    }
}

struct DisplayLevel: Identifiable {
    let id: String
    let label: String
    let value: Double
    let range: ClosedRange<Double>
}

enum PhysicalBrightness {
    typealias Read = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    typealias Write = @convention(c) (CGDirectDisplayID, Float) -> Int32

    private static let library = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY)
    private static let reader = library.flatMap { dlsym($0, "DisplayServicesGetBrightness") }
        .map { unsafeBitCast($0, to: Read.self) }
    private static let writer = library.flatMap { dlsym($0, "DisplayServicesSetBrightness") }
        .map { unsafeBitCast($0, to: Write.self) }

    static func read(on screen: CGDirectDisplayID) -> Double? {
        var result: Float = 0
        guard reader?(screen, &result) == 0, (0...1).contains(result) else { return nil }
        return Double(result)
    }

    static func set(_ value: Double, on screen: CGDirectDisplayID) -> Bool {
        writer?(screen, Float(value)) == 0
    }
}

private enum DisplayRotation {
    typealias SetAngle = @convention(c) (CGDirectDisplayID, Int32) -> Int32

    private static let library = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)
    static let setter = library.flatMap { dlsym($0, "SLSSetDisplayRotation") }
        .map { unsafeBitCast($0, to: SetAngle.self) }
}

@MainActor
final class DisplayControls: ObservableObject {
    @Published private(set) var devices: [DisplayDevice] = []
    @Published private(set) var selected: CGDirectDisplayID?
    @Published private(set) var modes: [DisplayMode] = []
    @Published private(set) var levels: [DisplayLevel] = []
    @Published private(set) var profiles: [URL] = []
    @Published private(set) var currentProfile: URL?
    @Published private(set) var virtualIDs: Set<CGDirectDisplayID> = []
    @Published private(set) var ddcInput: Int?
    @Published private(set) var ddcMuted: Bool?
    @Published private(set) var busy = false
    @Published private(set) var error: String?
    @Published private(set) var details: String?
    private let preview = DisplayPreview()
    @Published private(set) var showingPreview = false
    @Published private(set) var hdr: Bool?
    @Published private(set) var automaticBrightness: Bool?
    @Published private(set) var boosted: Set<CGDirectDisplayID> = []
    private var headroom: [CGDirectDisplayID: DisplayHeadroom] = [:]
    private var loaded: CGDirectDisplayID?
    private var dimmers: [CGDirectDisplayID: NSWindow] = [:]
    private var gamma: [CGDirectDisplayID: GammaAdjustment] = [:]
    private var virtualDisplays: [CGDirectDisplayID: UnsafeMutableRawPointer] = [:]

    init() { preview.onClose = { [weak self] in self?.showingPreview = false } }

    var mirrored: Bool { selected.map { CGDisplayIsInMirrorSet($0) != 0 } ?? false }
    var extendedRange: CGFloat? { selected.flatMap(DisplayDevice.screen)?.maximumPotentialExtendedDynamicRangeColorComponentValue }

    func reloadDevices() {
        devices = DisplayDevice.connected()
        if !devices.contains(where: { $0.id == selected }) {
            selected = devices.first(where: \.builtIn)?.id ?? devices.first?.id
        }
        for (id, boost) in headroom {
            if let screen = DisplayDevice.screen(for: id) { boost.update(screen: screen) }
            else { boost.stop() }
        }
        headroom = headroom.filter { DisplayDevice.screen(for: $0.key) != nil }
        boosted = Set(headroom.keys)
        for (id, window) in dimmers {
            if let screen = DisplayDevice.screen(for: id) {
                window.setFrame(screen.frame, display: false)
                if !window.isVisible { window.orderFrontRegardless() }
            }
            else { window.orderOut(nil) }
        }
    }

    var canOverrideEDID: Bool {
        #if arch(arm64)
        return selected.map { !virtualIDs.contains($0) && CGDisplayIsBuiltin($0) == 0 } ?? false
        #else
        return false
        #endif
    }

    var rotation: Int? {
        guard let selected, DisplayRotation.setter != nil,
              CGDisplayIsBuiltin(selected) == 0, !virtualIDs.contains(selected) else { return nil }
        return Int(CGDisplayRotation(selected).rounded())
    }

    func choose(_ id: CGDirectDisplayID) {
        selected = id
        Task { await refresh() }
    }

    func refresh() async {
        reloadDevices()
        guard !busy, let id = selected else { return }
        busy = true
        error = nil
        defer {
            busy = false
            if selected != id { Task { await refresh() } }
        }
        details = nil
        // DDC reads take a while. Keep this monitor's last values on screen until new ones arrive.
        let previousDDC = loaded == id ? levels.filter { $0.id.hasPrefix("ddc:") } : []
        if loaded != id {
            ddcInput = nil
            ddcMuted = nil
        }
        loaded = id
        modes = DisplayMode.available(on: id)
        hdr = DisplayHDR.state(id)
        let automaticState = CGDisplayIsBuiltin(id) != 0 ? flox_display_auto_brightness(id) : -1
        automaticBrightness = automaticState < 0 ? nil : automaticState == 1
        var available: [DisplayLevel] = []
        if let brightness = PhysicalBrightness.read(on: id) {
            available.append(.init(id: "brightness", label: "Parlaklık", value: brightness, range: 0.04...1))
        }
        if DisplayDevice.screen(for: id) != nil {
            available.append(.init(id: "softwareBrightness", label: "Yazılımsal parlaklık",
                                   value: 1 - (dimmers[id]?.alphaValue ?? 0), range: 0.15...1))
        }
        if gamma[id] != nil || GammaAdjustment.read(id) != nil {
            available.append(.init(id: "contrast", label: "Kontrast", value: gamma[id]?.value ?? 0, range: -0.5...0.5))
        }
        levels = available + previousDDC
        currentProfile = ColorSyncProfileCreateWithDisplayID(id).flatMap {
            let profile = $0.takeRetainedValue()
            return ColorSyncProfileGetURL(profile, nil)?.takeUnretainedValue() as URL?
        }
        profiles = Self.installedProfiles(current: currentProfile)
        if !virtualIDs.contains(id), CGDisplayIsBuiltin(id) == 0, DisplayDDC.executable != nil {
            for (control, title) in [("luminance", "Parlaklık (DDC)"), ("contrast", "Kontrast (DDC)"), ("volume", "Monitör sesi (DDC)")] {
                guard selected == id else { return }
                if let value = await DisplayDDC.read(control, on: id),
                   let limit = await DisplayDDC.read(control, operation: "max", on: id), limit > 0 {
                    available.append(.init(id: "ddc:" + control, label: title, value: Double(value) / Double(limit), range: 0...1))
                }
            }
            let input = await DisplayDDC.read("input", on: id)
            let mute = await DisplayDDC.read("mute", on: id)
            guard selected == id else { return }
            ddcInput = input
            ddcMuted = mute.flatMap { $0 == 1 ? true : $0 == 2 ? false : nil }
        }
        levels = available
    }

    func changeMode(_ choice: DisplayMode) async {
        guard let id = selected, modes.contains(where: { $0.id == choice.id }) else { return }
        guard CGDisplaySetDisplayMode(id, choice.mode, nil) == .success else { return fail("Bu ekran modu uygulanamadı.") }
        await refresh()
    }

    func setAutomaticBrightness(_ enabled: Bool) async {
        guard let id = selected, CGDisplayIsBuiltin(id) != 0, automaticBrightness != nil else { return }
        guard flox_set_display_auto_brightness(id, enabled ? 1 : 0) != 0 else {
            return fail("Otomatik parlaklık ayarı uygulanamadı.")
        }
        await refresh()
    }

    func setRotation(_ degrees: Int) async {
        guard let id = selected, rotation != nil, [0, 90, 180, 270].contains(degrees) else { return }
        guard DisplayRotation.setter?(id, Int32(degrees)) == 0 else {
            return fail("Ekran döndürme ayarını kabul etmedi.")
        }
        await refresh()
    }

    func changeLevel(_ feature: String, value: Double) async {
        guard let id = selected, value.isFinite, !busy else { return }
        error = nil
        let success: Bool
        switch feature {
        case "brightness":
            success = PhysicalBrightness.set(min(1, max(0.04, value)), on: id)
        case "softwareBrightness":
            success = setDimmer(min(1, max(0.15, value)), on: id)
        case "contrast":
            var adjustment = gamma[id] ?? GammaAdjustment.read(id)
            success = adjustment?.apply(min(0.5, max(-0.5, value)), to: id) ?? false
            if success { gamma[id] = adjustment }
        default:
            guard feature.hasPrefix("ddc:") else { return }
            let control = String(feature.dropFirst(4))
            if let limit = await DisplayDDC.read(control, operation: "max", on: id) {
                success = await DisplayDDC.write(control, value: Int((Double(limit) * min(1, max(0, value))).rounded()), on: id)
            } else { success = false }
        }
        guard success else { return fail("Ekran ayarı uygulanamadı.") }
        await refresh()
    }

    func setHardware(_ control: String, value: Int) async {
        guard let id = selected else { return }
        guard await DisplayDDC.write(control, value: value, on: id) else { return fail("Monitör DDC komutunu kabul etmedi.") }
        await refresh()
    }

    func changeProfile(_ url: URL?) async {
        guard let id = selected, let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { return }
        if let url, !profiles.contains(url) { return }
        let value: Any = url.map { $0 as Any } ?? NSNull()
        guard let displayClass = kColorSyncDisplayDeviceClass?.takeUnretainedValue(),
              let key = kColorSyncDeviceDefaultProfileID?.takeUnretainedValue() as String?,
              ColorSyncDeviceSetCustomProfiles(displayClass, uuid, [key: value] as CFDictionary) else {
            return fail("Renk profili uygulanamadı.")
        }
        await refresh()
    }

    func mirror(to target: CGDirectDisplayID?) async {
        guard let id = selected else { return }
        if let target, target == id || !devices.contains(where: { $0.id == target }) { return }
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success, let config else { return fail("Ekran yapılandırması açılamadı.") }
        let followers = devices.filter { CGDisplayMirrorsDisplay($0.id) == id }.map(\.id)
        let changes = target.map { [$0] } ?? (followers.isEmpty ? [id] : followers)
        for change in changes {
            guard CGConfigureDisplayMirrorOfDisplay(config, change, target == nil ? kCGNullDirectDisplay : id) == .success else {
                CGCancelDisplayConfiguration(config)
                return fail("Yansıtma ayarı uygulanamadı.")
            }
        }
        guard CGCompleteDisplayConfiguration(config, .forSession) == .success else {
            return fail("Yansıtma ayarı uygulanamadı.")
        }
        await refresh()
    }

    func setHDR(_ active: Bool) async {
        guard let selected, DisplayHDR.state(selected) != nil else { return }
        DisplayHDR.set(active, on: selected)
        try? await Task.sleep(for: .milliseconds(650))
        await refresh()
        if self.selected == selected, hdr != active { fail("Ekran HDR değişikliğini kabul etmedi.") }
    }

    func setBoosted(_ enabled: Bool) {
        guard let selected else { return }
        if enabled {
            guard headroom[selected] == nil, let screen = DisplayDevice.screen(for: selected),
                  let boost = DisplayHeadroom(screen: screen) else { return }
            headroom[selected] = boost
            boosted.insert(selected)
        } else {
            headroom.removeValue(forKey: selected)?.stop()
            boosted.remove(selected)
        }
    }

    static func validEDID(_ bytes: [UInt8]) -> Bool {
        guard [128, 256].contains(bytes.count), bytes.count == (Int(bytes[126]) + 1) * 128,
              bytes.prefix(8).elementsEqual([0, 255, 255, 255, 255, 255, 255, 0]) else { return false }
        return stride(from: 0, to: bytes.count, by: 128).allSatisfy { start in
            bytes[start..<start + 128].reduce(UInt8(0), &+) == 0
        }
    }

    func selectAndApplyEDID() {
        guard let id = selected, canOverrideEDID else { return }
        let panel = NSOpenPanel()
        panel.message = "Seçili harici ekran için geçerli bir EDID dosyası seç."
        panel.canChooseDirectories = false
        NSApp.activate()
        panel.begin { [weak self] response in
            guard let self, response == .OK, let file = panel.url,
                  self.selected == id, self.canOverrideEDID else { return }
            Task { await self.applyEDID(file: file, to: id) }
        }
    }

    func resetEDID() async {
        guard let id = selected, canOverrideEDID else { return }
        await applyEDID(file: nil, to: id)
    }

    private func applyEDID(file: URL?, to id: CGDirectDisplayID) async {
        let code: Int32
        if let file {
            do {
                let handle = try FileHandle(forReadingFrom: file)
                defer { try? handle.close() }
                let bytes = Array(try handle.read(upToCount: 257) ?? Data())
                guard Self.validEDID(bytes) else { return fail("EDID biçimi veya blok sağlama toplamı geçersiz.") }
                code = bytes.withUnsafeBufferPointer { flox_set_virtual_edid(id, $0.baseAddress, UInt32($0.count)) }
            } catch {
                return fail("EDID dosyası okunamadı.")
            }
        } else {
            code = flox_set_virtual_edid(id, nil, 0)
        }
        guard code == 0 else { return fail("Bu bağlantı geçici EDID değişikliğini kabul etmedi.") }
        await refresh()
    }

    func createVirtualScreen() async {
        var id: UInt32 = 0
        guard let handle = flox_virtual_display_create(UInt32.random(in: 1...UInt32.max), &id) else {
            return fail("Bu macOS sürümünde sanal ekran oluşturulamadı.")
        }
        virtualDisplays[id] = handle
        virtualIDs.insert(id)
        await refresh()
    }

    func closeVirtualScreen(_ id: CGDirectDisplayID) async {
        if let handle = virtualDisplays.removeValue(forKey: id) {
            flox_virtual_display_destroy(handle)
            virtualIDs.remove(id)
        }
        await refresh()
    }

    func inspectConnection() async {
        guard let id = selected else { return }
        let local = "Ekran ID: \(id)\nÜretici: \(CGDisplayVendorNumber(id))\nModel: \(CGDisplayModelNumber(id))\nDönüş: \(Int(CGDisplayRotation(id)))°"
        let extra = await DisplayDDC.describe()
        details = extra.map { local + "\n\n" + $0 } ?? local
    }

    func startPreview(on targetID: CGDirectDisplayID? = nil) async {
        guard let selected, targetID != selected else { return }
        if let targetID, DisplayDevice.screen(for: targetID) == nil { return }
        error = nil
        do {
            try await preview.show(source: selected, target: targetID.flatMap(DisplayDevice.screen))
            showingPreview = preview.isShowing
        } catch {
            fail("Önizleme açılamadı. macOS Ekran Kaydı iznini ve ekran bağlantısını kontrol et.")
        }
    }

    func stopPreview() {
        preview.stop()
        showingPreview = false
    }

    func openSystemDisplaySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Displays-Settings.extension") { NSWorkspace.shared.open(url) }
    }

    func stop() {
        stopPreview()
        for boost in headroom.values { boost.stop() }
        headroom.removeAll()
        boosted.removeAll()
        for (id, adjust) in gamma { adjust.restore(to: id) }
        for handle in virtualDisplays.values { flox_virtual_display_destroy(handle) }
        for dimmer in dimmers.values { dimmer.orderOut(nil) }
        gamma.removeAll()
        virtualDisplays.removeAll()
        virtualIDs.removeAll()
        dimmers.removeAll()
    }

    private func fail(_ message: String) { error = message }

    private func setDimmer(_ brightness: Double, on id: CGDirectDisplayID) -> Bool {
        guard let screen = DisplayDevice.screen(for: id) else { return false }
        if brightness >= 1 {
            dimmers.removeValue(forKey: id)?.orderOut(nil)
            return true
        }
        let window = dimmers[id] ?? NSWindow(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.backgroundColor = .black
        window.ignoresMouseEvents = true
        window.hasShadow = false
        window.level = .statusBar - 2
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        window.alphaValue = 1 - brightness
        window.orderFrontRegardless()
        dimmers[id] = window
        return true
    }

    private static func installedProfiles(current: URL?) -> [URL] {
        let roots = ["/System/Library/ColorSync/Profiles", "/Library/ColorSync/Profiles",
                     URL.libraryDirectory.appending(path: "ColorSync/Profiles").path]
        var found = Set(current.map { [$0] } ?? [])
        for root in roots {
            let directory = URL(fileURLWithPath: root, isDirectory: true)
            guard let files = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: nil,
                                                              options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { continue }
            for case let file as URL in files where ["icc", "icm"].contains(file.pathExtension.lowercased()) {
                found.insert(file)
            }
        }
        return found.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }
}

private struct GammaAdjustment {
    let red: [CGGammaValue]
    let green: [CGGammaValue]
    let blue: [CGGammaValue]
    var value: Double = 0

    static func read(_ id: CGDirectDisplayID) -> Self? {
        let capacity = min(4096, CGDisplayGammaTableCapacity(id))
        guard capacity > 1 else { return nil }
        var r = [CGGammaValue](repeating: 0, count: Int(capacity))
        var g = r
        var b = r
        var count: UInt32 = 0
        guard CGGetDisplayTransferByTable(id, capacity, &r, &g, &b, &count) == .success,
              count > 1, count <= capacity else { return nil }
        return Self(red: Array(r.prefix(Int(count))), green: Array(g.prefix(Int(count))), blue: Array(b.prefix(Int(count))))
    }

    mutating func apply(_ value: Double, to id: CGDirectDisplayID) -> Bool {
        func mapped(_ component: [CGGammaValue]) -> [CGGammaValue] {
            component.map { min(1, max(0, ($0 - 0.5) * Float(1 + value) + 0.5)) }
        }
        guard CGSetDisplayTransferByTable(id, UInt32(red.count), mapped(red), mapped(green), mapped(blue)) == .success else {
            return false
        }
        self.value = value
        return true
    }

    func restore(to id: CGDirectDisplayID) {
        _ = CGSetDisplayTransferByTable(id, UInt32(red.count), red, green, blue)
    }
}

private enum DisplayDDC {
    static var executable: URL? {
        let url = Bundle.main.bundleURL.appending(path: "Contents/MacOS/flox-ddc")
        return FileManager.default.isExecutableFile(atPath: url.path) ? url : nil
    }

    static func read(_ control: String, operation: String = "get", on id: CGDirectDisplayID) async -> Int? {
        guard let executable, let result = try? await Command.run(executable, ["display", "id=\(id)", operation, control],
                                                                  timeout: 3, includeStandardError: false) else { return nil }
        return Int(result)
    }

    static func write(_ control: String, value: Int, on id: CGDirectDisplayID) async -> Bool {
        guard let executable else { return false }
        return (try? await Command.run(executable, ["display", "id=\(id)", "set", control, String(value)], timeout: 3)) != nil
    }

    static func describe() async -> String? {
        guard let executable else { return nil }
        return try? await Command.run(executable, ["display", "list", "all", "detailed"], timeout: 4, includeStandardError: false)
    }
}

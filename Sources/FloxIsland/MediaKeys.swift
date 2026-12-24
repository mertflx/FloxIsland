import AppKit
import ApplicationServices

// Handles volume and brightness keys in place of macOS, so its own indicator does not appear.
// This needs the Accessibility permission. Only media keys reach the tap, never typed text.
@MainActor
final class MediaKeys {
    enum Key: Int { case volumeUp = 0, volumeDown = 1, brightnessUp = 2, brightnessDown = 3, mute = 7 }

    var handle: ((Key, _ fine: Bool) -> Bool)?
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private static let systemDefined: UInt32 = 14

    static var trusted: Bool { AXIsProcessTrusted() }
    static func requestTrust() {
        _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
    }

    func setEnabled(_ enabled: Bool) {
        guard enabled else { stop(); return }
        guard tap == nil, Self.trusted else { return }
        let callback: CGEventTapCallBack = { _, type, event, context in
            guard let context else { return Unmanaged.passUnretained(event) }
            let keys = Unmanaged<MediaKeys>.fromOpaque(context).takeUnretainedValue()
            let consumed = MainActor.assumeIsolated { keys.receive(type, event) }
            return consumed ? nil : Unmanaged.passUnretained(event)
        }
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                           eventsOfInterest: CGEventMask(1) << Self.systemDefined, callback: callback,
                                           userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return }
        tap = port
        source = CFMachPortCreateRunLoopSource(nil, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    }

    func stop() {
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
        tap = nil
        source = nil
    }

    private func receive(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        }
        guard type.rawValue == Self.systemDefined, let native = NSEvent(cgEvent: event), native.subtype.rawValue == 8,
              let press = Self.decode(native.data1) else { return false }
        guard press.down else { return false }
        return handle?(press.key, native.modifierFlags.isSuperset(of: [.shift, .option])) ?? false
    }

    nonisolated static func decode(_ data: Int) -> (key: Key, down: Bool)? {
        Key(rawValue: (data & 0xFFFF_0000) >> 16).map { ($0, (data & 0xFF00) >> 8 == 0x0A) }
    }
}

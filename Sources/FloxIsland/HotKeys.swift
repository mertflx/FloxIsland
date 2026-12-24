import Carbon.HIToolbox
import Foundation

enum HotKeyChoice: String, CaseIterable {
    case option, controlOption, off

    func title(key: String) -> String {
        switch self {
        case .option: "⌥\(key)"
        case .controlOption: "⌃⌥\(key)"
        case .off: "Kapalı"
        }
    }

    var modifiers: UInt32? {
        switch self {
        case .option: UInt32(optionKey)
        case .controlOption: UInt32(controlKey | optionKey)
        case .off: nil
        }
    }
}

// Carbon hot keys work system-wide without the Accessibility permission.
@MainActor
final class HotKeys {
    enum Action: UInt32 { case panel = 1, clipboard = 2 }

    var perform: ((Action) -> Void)?
    private var registered: [Action: EventHotKeyRef] = [:]
    private var handler: EventHandlerRef?

    @discardableResult
    func register(_ action: Action, _ choice: HotKeyChoice) -> Bool {
        installHandler()
        if let old = registered.removeValue(forKey: action) { UnregisterEventHotKey(old) }
        guard let modifiers = choice.modifiers else { return true }
        let code = action == .panel ? kVK_Space : kVK_ANSI_V
        var reference: EventHotKeyRef?
        let id = EventHotKeyID(signature: 0x464C_4F58, id: action.rawValue)
        guard RegisterEventHotKey(UInt32(code), modifiers, id, GetApplicationEventTarget(), 0, &reference) == noErr,
              let reference else { return false }
        registered[action] = reference
        return true
    }

    func stop() {
        registered.values.forEach { UnregisterEventHotKey($0) }
        registered.removeAll()
        if let handler { RemoveEventHandler(handler) }
        handler = nil
    }

    private func installHandler() {
        guard handler == nil else { return }
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                                    MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr,
                  let action = Action(rawValue: id.id) else { return OSStatus(eventNotHandledErr) }
            let keys = Unmanaged<HotKeys>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { keys.perform?(action) }
            return noErr
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }
}

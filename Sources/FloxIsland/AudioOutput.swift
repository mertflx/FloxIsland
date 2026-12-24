import AudioToolbox
import CoreAudio
import Foundation

// Reads the default output through Core Audio, which needs no Bluetooth or microphone permission.
@MainActor
final class AudioOutput {
    var onLevel: ((Double, Bool) -> Void)?
    var onBluetoothDevice: ((String) -> Void)?

    private var device = AudioObjectID(kAudioObjectUnknown)
    private var bluetooth: Set<String> = []
    private var quietUntil = Date.distantPast
    private var levelListener: AudioObjectPropertyListenerBlock?
    private static let system = AudioObjectID(kAudioObjectSystemObject)

    private static func address(_ selector: AudioObjectPropertySelector,
                                _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }
    private static let volume = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioObjectPropertyScopeOutput)
    private static let mute = address(kAudioDevicePropertyMute, kAudioObjectPropertyScopeOutput)

    func start() {
        bluetooth = Self.bluetoothOutputs()
        listen(to: kAudioHardwarePropertyDefaultOutputDevice) { [weak self] in self?.bind() }
        listen(to: kAudioHardwarePropertyDevices) { [weak self] in self?.devicesChanged() }
        bind()
    }

    var level: Double? { Self.read(device, Self.volume, Float32(0)).map(Double.init) }
    var muted: Bool { Self.read(device, Self.mute, UInt32(0)) == 1 }

    var adjustable: Bool {
        var address = Self.volume
        var settable: DarwinBoolean = false
        return AudioObjectIsPropertySettable(device, &address, &settable) == noErr && settable.boolValue
    }

    func setLevel(_ value: Double) {
        Self.write(device, Self.volume, Float32(min(1, max(0, value))))
        if muted, value > 0 { setMuted(false) }
    }

    func setMuted(_ value: Bool) { Self.write(device, Self.mute, UInt32(value ? 1 : 0)) }

    private func listen(to selector: AudioObjectPropertySelector, _ action: @escaping @MainActor () -> Void) {
        var address = Self.address(selector)
        AudioObjectAddPropertyListenerBlock(Self.system, &address, .main) { _, _ in
            MainActor.assumeIsolated { action() }
        }
    }

    private func bind() {
        var volume = Self.volume
        var mute = Self.mute
        if let levelListener {
            AudioObjectRemovePropertyListenerBlock(device, &volume, .main, levelListener)
            AudioObjectRemovePropertyListenerBlock(device, &mute, .main, levelListener)
        }
        device = Self.read(Self.system, Self.address(kAudioHardwarePropertyDefaultOutputDevice), AudioObjectID(0)) ?? 0
        // Switching outputs reports the new device's stored level. That is not a user change.
        quietUntil = Date().addingTimeInterval(1)
        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            MainActor.assumeIsolated {
                guard let self, Date() > self.quietUntil, let level = self.level else { return }
                self.onLevel?(level, self.muted)
            }
        }
        levelListener = listener
        AudioObjectAddPropertyListenerBlock(device, &volume, .main, listener)
        AudioObjectAddPropertyListenerBlock(device, &mute, .main, listener)
    }

    private func devicesChanged() {
        let now = Self.bluetoothOutputs()
        if let added = now.subtracting(bluetooth).first { onBluetoothDevice?(added) }
        bluetooth = now
    }

    private static func bluetoothOutputs() -> Set<String> {
        var address = address(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.stride)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &ids) == noErr else { return [] }
        return Set(ids.compactMap { id in
            let transport = read(id, Self.address(kAudioDevicePropertyTransportType), UInt32(0))
            guard transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE else { return nil }
            var streams = Self.address(kAudioDevicePropertyStreams, kAudioObjectPropertyScopeOutput)
            var streamSize: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(id, &streams, 0, nil, &streamSize) == noErr, streamSize > 0 else { return nil }
            return name(of: id)
        })
    }

    private static func name(of id: AudioObjectID) -> String? {
        var address = address(kAudioObjectPropertyName)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value?.takeRetainedValue() as String?
    }

    private static func read<T>(_ object: AudioObjectID, _ property: AudioObjectPropertyAddress, _ initial: T) -> T? {
        var address = property
        var value = initial
        var size = UInt32(MemoryLayout<T>.size)
        guard AudioObjectHasProperty(object, &address),
              AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value
    }

    private static func write<T>(_ object: AudioObjectID, _ property: AudioObjectPropertyAddress, _ value: T) {
        var address = property
        var value = value
        AudioObjectSetPropertyData(object, &address, 0, nil, UInt32(MemoryLayout<T>.size), &value)
    }
}

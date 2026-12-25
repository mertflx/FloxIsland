import Foundation

struct BatteryPart: Equatable {
    let title: String
    let level: Double
}

// system_profiler already knows the levels, so the app needs no Bluetooth permission of its own.
enum HeadphoneBattery {
    static func read(_ name: String) async -> [BatteryPart] {
        let output = try? await Command.run(URL(fileURLWithPath: "/usr/sbin/system_profiler"),
                                            ["SPBluetoothDataType", "-json"], includeStandardError: false)
        return output.map { parse(Data($0.utf8), name: name) } ?? []
    }

    static func parse(_ data: Data, name: String) -> [BatteryPart] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let controllers = root["SPBluetoothDataType"] as? [[String: Any]] else { return [] }
        let connected = controllers.flatMap { $0["device_connected"] as? [[String: Any]] ?? [] }
        // Sound and Bluetooth settings can spell a renamed device differently. One connected headset is still unambiguous.
        let headsets = connected.flatMap { $0.values.compactMap { $0 as? [String: Any] } }
            .filter { ["Headphones", "Headset"].contains($0["device_minorType"] as? String) }
        guard let device = connected.lazy.compactMap({ $0[name] as? [String: Any] }).first
                ?? (headsets.count == 1 ? headsets[0] : nil) else { return [] }
        return [("Sol", "Left"), ("Sağ", "Right"), ("Kutu", "Case"), ("Pil", "Main")].compactMap { title, key in
            guard let text = device["device_batteryLevel" + key] as? String,
                  let value = Double(text.trimmingCharacters(in: CharacterSet(charactersIn: "% "))) else { return nil }
            return BatteryPart(title: title, level: min(1, max(0, value / 100)))
        }
    }
}

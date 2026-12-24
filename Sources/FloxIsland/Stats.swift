import Darwin
import Foundation
import Hardware
import IOKit.ps

struct StatsSnapshot: Sendable {
    var cpu: Double?
    var temperature: Double?
    var usedMemory: UInt64?
    var totalMemory = ProcessInfo.processInfo.physicalMemory
    var battery: Int?
    var pluggedIn = false
    var thermalState = ProcessInfo.processInfo.thermalState
}

enum ProcessMetric: String, Sendable {
    case cpu = "En çok işlemci kullanan işlemler"
    case memory = "En çok bellek kullanan işlemler"

    func formatted(_ value: Double) -> String {
        switch self {
        case .cpu: value.formatted(.percent.precision(.fractionLength(0)))
        case .memory: Int64(value).formatted(.byteCount(style: .memory))
        }
    }
}

struct ProcessUsage: Identifiable, Sendable {
    let id: pid_t
    let name: String
    let value: Double

    private struct Sample {
        let started: UInt64
        let cpu: UInt64
        let memory: UInt64
    }

    // proc_pid_rusage reports CPU time in Mach ticks. They equal nanoseconds only on Intel.
    private static let nanosecondsPerTick: Double = {
        var info = mach_timebase_info_data_t()
        guard mach_timebase_info(&info) == KERN_SUCCESS, info.denom > 0 else { return 1 }
        return Double(info.numer) / Double(info.denom)
    }()

    static func top(_ metric: ProcessMetric) async -> [Self] {
        let start = ProcessInfo.processInfo.systemUptime
        let baseline = metric == .cpu ? snapshot() : [:]
        if metric == .cpu {
            do { try await Task.sleep(for: .milliseconds(450)) } catch { return [] }
        }
        let current = snapshot()
        let interval = max(0.001, ProcessInfo.processInfo.systemUptime - start)
        let ranked = current.compactMap { pid, sample -> (pid_t, Double)? in
            if metric == .memory {
                return sample.memory > 0 ? (pid, Double(sample.memory)) : nil
            }
            guard let previous = baseline[pid], previous.started == sample.started, sample.cpu > previous.cpu else { return nil }
            return (pid, Double(sample.cpu - previous.cpu) * nanosecondsPerTick / (1_000_000_000 * interval))
        }.sorted { $0.1 == $1.1 ? $0.0 < $1.0 : $0.1 > $1.1 }
        return ranked.prefix(5).map { pid, value in
            var name = [CChar](repeating: 0, count: Int(MAXPATHLEN))
            let length = proc_name(pid, &name, UInt32(name.count))
            return Self(id: pid, name: length > 0 ? String(cString: name) : "PID \(pid)", value: value)
        }
    }

    private static func snapshot() -> [pid_t: Sample] {
        let bytes = proc_listpids(UInt32(PROC_ALL_PIDS), 0, nil, 0)
        guard bytes > 0 else { return [:] }
        var pids = [pid_t](repeating: 0, count: 64 + Int(bytes) / MemoryLayout<pid_t>.stride)
        let used = pids.withUnsafeMutableBytes { buffer in
            proc_listpids(UInt32(PROC_ALL_PIDS), 0, buffer.baseAddress, Int32(buffer.count))
        }
        var results: [pid_t: Sample] = [:]
        for pid in pids.prefix(max(0, Int(used)) / MemoryLayout<pid_t>.stride) where pid > 0 {
            var info = rusage_info_v4()
            let result = withUnsafeMutablePointer(to: &info) { pointer in
                proc_pid_rusage(pid, Int32(RUSAGE_INFO_V4),
                                UnsafeMutableRawPointer(pointer).assumingMemoryBound(to: rusage_info_t?.self))
            }
            guard result == 0 else { continue }
            results[pid] = Sample(started: info.ri_proc_start_abstime, cpu: info.ri_user_time &+ info.ri_system_time,
                                  memory: info.ri_phys_footprint)
        }
        return results
    }
}

extension ProcessInfo.ThermalState {
    var title: String {
        switch self {
        case .nominal: "Normal"
        case .fair: "Ilık"
        case .serious: "Yüksek"
        case .critical: "Kritik"
        @unknown default: "—"
        }
    }
}

actor StatsSampler {
    private var previousTicks: [UInt32]?
    private var temperature: Double?
    private var lastTemperatureRead: TimeInterval = -.infinity

    func sample() -> StatsSnapshot {
        var snapshot = StatsSnapshot()
        snapshot.cpu = cpuUsage()
        snapshot.usedMemory = memoryUsage()

        let now = ProcessInfo.processInfo.systemUptime
        if now - lastTemperatureRead >= 4 {
            let value = flox_cpu_temperature()
            temperature = value.isFinite ? value : nil
            lastTemperatureRead = now
        }
        snapshot.temperature = temperature

        if let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
           let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef],
           let source = sources.first,
           let properties = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
           let current = properties[kIOPSCurrentCapacityKey] as? Int,
           let maximum = properties[kIOPSMaxCapacityKey] as? Int, maximum > 0 {
            snapshot.battery = 100 * current / maximum
            snapshot.pluggedIn = (properties[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue
        }
        return snapshot
    }

    private func cpuUsage() -> Double? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.stride / MemoryLayout<integer_t>.stride)
        let capacity = Int(count)
        let status = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: capacity) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard status == KERN_SUCCESS else { return nil }
        let ticks = [info.cpu_ticks.0, info.cpu_ticks.1, info.cpu_ticks.2, info.cpu_ticks.3]
        defer { previousTicks = ticks }
        guard let previousTicks else { return nil }
        let deltas = zip(ticks, previousTicks).map { UInt64($0 &- $1) }
        let total = deltas.reduce(0, +)
        guard total > 0 else { return nil }
        return Double(total - deltas[Int(CPU_STATE_IDLE)]) / Double(total)
    }

    private func memoryUsage() -> UInt64? {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        let capacity = Int(count)
        let status = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: capacity) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard status == KERN_SUCCESS else { return nil }
        let resident = UInt64(stats.active_count) + UInt64(stats.inactive_count)
        let cached = UInt64(stats.external_page_count) + UInt64(stats.purgeable_count)
        let appPages = resident - min(resident, cached)
        let usedPages = appPages + UInt64(stats.wire_count) + UInt64(stats.compressor_page_count)
        return min(UInt64(vm_kernel_page_size) * usedPages, ProcessInfo.processInfo.physicalMemory)
    }
}

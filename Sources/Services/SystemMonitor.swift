import AppKit
import Combine
import Darwin
import IOKit.ps

@MainActor
final class SystemMonitor: ObservableObject {
    struct Power {
        let percent: Int
        let connected: Bool
    }

    @Published private(set) var cpu: [Double] = []
    @Published private(set) var memory: Double?
    @Published private(set) var diskFree: Int64?
    @Published private(set) var power: Power?
    @Published private(set) var network: Network?
    @Published private(set) var microphoneInUse = false
    @Published private(set) var cameraInUse = false

    /// Bytes per second across the Mac's physical interfaces.
    struct Network: Equatable {
        let down: Double
        let up: Double
    }

    private var previousTraffic: (time: TimeInterval, counters: [String: (UInt32, UInt32)])?

    private var previousTicks: [UInt32]?
    private var lastDiskCheck: Date?

    func sample() {
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        sampleCPU(host)
        memory = memoryUsage(host)
        power = powerSource()
        sampleNetwork()
        let microphone = DeskReadings.microphoneInUse(), camera = DeskReadings.cameraInUse()
        if microphone != microphoneInUse { microphoneInUse = microphone }
        if camera != cameraInUse { cameraInUse = camera }
        if lastDiskCheck?.timeIntervalSinceNow ?? -.infinity < -30 {
            let location = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
            let volume = try? location.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey])
            // Some volumes report 0 for "important usage". Fall back to the plain figure.
            diskFree = volume?.volumeAvailableCapacityForImportantUsage.flatMap { $0 > 0 ? $0 : nil }
                ?? volume?.volumeAvailableCapacity.map(Int64.init)
            lastDiskCheck = Date()
        }
    }

    static func rate(_ bytes: Double) -> String {
        if bytes >= 1_000_000 { return String(format: "%.1f MB/s", bytes / 1_000_000) }
        return "\(Int(bytes / 1_000)) KB/s"
    }

    private func sampleNetwork() {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0 else { return }
        defer { freeifaddrs(head) }
        var counters: [String: (UInt32, UInt32)] = [:]
        for entry in sequence(first: head, next: { $0?.pointee.ifa_next }) {
            guard let item = entry?.pointee, let address = item.ifa_addr, address.pointee.sa_family == UInt8(AF_LINK),
                  let data = item.ifa_data else { continue }
            let name = String(cString: item.ifa_name)
            // en* only. VPN tunnels (utun*) would count the same traffic twice.
            guard name.hasPrefix("en") else { continue }
            let stats = data.assumingMemoryBound(to: if_data.self).pointee
            counters[name] = (stats.ifi_ibytes, stats.ifi_obytes)
        }
        let now = ProcessInfo.processInfo.systemUptime
        defer { previousTraffic = (now, counters) }
        guard let previousTraffic, now > previousTraffic.time else { return }
        var down = 0.0, up = 0.0
        for (name, value) in counters {
            guard let old = previousTraffic.counters[name] else { continue }
            // The kernel counters are 32-bit and wrap, so subtract with overflow.
            down += Double(value.0 &- old.0)
            up += Double(value.1 &- old.1)
        }
        let elapsed = now - previousTraffic.time
        network = Network(down: down / elapsed, up: up / elapsed)
    }

    private func sampleCPU(_ host: host_t) {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return }
        let ticks = [info.cpu_ticks.0, info.cpu_ticks.1, info.cpu_ticks.2, info.cpu_ticks.3]
        defer { previousTicks = ticks }
        guard let previousTicks else { return }
        let deltas = zip(ticks, previousTicks).map { UInt64($0.0 &- $0.1) }
        let total = deltas.reduce(UInt64(0), +)
        guard total > 0 else { return }
        let idle = deltas[Int(CPU_STATE_IDLE)]
        cpu = Array(cpu.suffix(29)) + [1 - Double(idle) / Double(total)]
    }

    // Estimate resident usage from active, wired and compressed pages.
    private func memoryUsage(_ host: host_t) -> Double? {
        var size: vm_size_t = 0
        guard host_page_size(host, &size) == KERN_SUCCESS else { return nil }
        var info = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let pages = UInt64(info.active_count) + UInt64(info.wire_count) + UInt64(info.compressor_page_count)
        return min(1, Double(pages) * Double(size) / Double(ProcessInfo.processInfo.physicalMemory))
    }

    private func powerSource() -> Power? {
        guard let data = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(data)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in sources {
            guard let description = IOPSGetPowerSourceDescription(data, source)?.takeUnretainedValue() as? [String: Any],
                  description[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let capacity = description[kIOPSCurrentCapacityKey] as? Int,
                  let maximum = description[kIOPSMaxCapacityKey] as? Int, maximum > 0 else { continue }
            let connected = description[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
            return Power(percent: Int((100 * Double(capacity) / Double(maximum)).rounded()), connected: connected)
        }
        return nil
    }
}


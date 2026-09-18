import Foundation
import Darwin
import IOKit.ps

// MARK: - SystemStats

/// Snapshot of host system performance metrics and power status.
public struct SystemStats: Sendable, Equatable {
    /// Overall CPU usage fraction from 0.0 to 1.0 (e.g. 0.045 = 4.5%).
    public let cpuUsage: Double
    /// Active, wired, and compressed memory used in bytes.
    public let ramUsedBytes: UInt64
    /// Total host physical memory in bytes.
    public let ramTotalBytes: UInt64
    /// Battery charge level percentage from 0 to 100, or nil if running on AC power without a battery.
    public let batteryPercentage: Int?
    /// Whether the battery is actively charging from power source.
    public let isCharging: Bool
    /// Timestamp when this snapshot was captured.
    public let timestamp: Date

    public var ramUsedGB: Double {
        Double(ramUsedBytes) / 1_073_741_824.0
    }

    public var ramTotalGB: Double {
        Double(ramTotalBytes) / 1_073_741_824.0
    }

    public var ramUsagePercentage: Double {
        guard ramTotalBytes > 0 else { return 0.0 }
        return (Double(ramUsedBytes) / Double(ramTotalBytes)) * 100.0
    }

    public var formattedCPU: String {
        String(format: "CPU: %.1f%%", cpuUsage * 100.0)
    }

    public var formattedRAM: String {
        String(format: "RAM: %.1fG", ramUsedGB)
    }

    public var formattedBattery: String {
        if let pct = batteryPercentage {
            return isCharging ? "\(pct)% ⚡" : "\(pct)%"
        } else {
            return "AC"
        }
    }

    public var formattedTime: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEE MMM d  HH:mm:ss"
        return formatter.string(from: timestamp)
    }

    public init(
        cpuUsage: Double,
        ramUsedBytes: UInt64,
        ramTotalBytes: UInt64,
        batteryPercentage: Int?,
        isCharging: Bool,
        timestamp: Date = Date()
    ) {
        self.cpuUsage = cpuUsage
        self.ramUsedBytes = ramUsedBytes
        self.ramTotalBytes = ramTotalBytes
        self.batteryPercentage = batteryPercentage
        self.isCharging = isCharging
        self.timestamp = timestamp
    }
}

// MARK: - SystemStatsProvider

/// Thread-safe provider for querying live host CPU, memory, battery, and clock metrics.
public final class SystemStatsProvider: @unchecked Sendable {

    private static let sharedLock = NSLock()
    nonisolated(unsafe) private static var previousCPULoad: host_cpu_load_info?

    /// Samples live system statistics.
    public static func currentStats() -> SystemStats {
        let cpu = sampleCPU()
        let (usedRAM, totalRAM) = sampleRAM()
        let (battery, isCharging) = sampleBattery()

        return SystemStats(
            cpuUsage: cpu,
            ramUsedBytes: usedRAM,
            ramTotalBytes: totalRAM,
            batteryPercentage: battery,
            isCharging: isCharging,
            timestamp: Date()
        )
    }

    private static func sampleCPU() -> Double {
        sharedLock.lock()
        defer { sharedLock.unlock() }

        var load = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.size / MemoryLayout<integer_t>.size)

        let hostPort = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, hostPort) }

        let kr = withUnsafeMutablePointer(to: &load) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(hostPort, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }

        guard kr == KERN_SUCCESS else { return 0.0 }

        guard let prev = previousCPULoad else {
            previousCPULoad = load
            return 0.0
        }

        let user = Double(load.cpu_ticks.0 >= prev.cpu_ticks.0 ? load.cpu_ticks.0 - prev.cpu_ticks.0 : 0)
        let sys  = Double(load.cpu_ticks.1 >= prev.cpu_ticks.1 ? load.cpu_ticks.1 - prev.cpu_ticks.1 : 0)
        let idle = Double(load.cpu_ticks.2 >= prev.cpu_ticks.2 ? load.cpu_ticks.2 - prev.cpu_ticks.2 : 0)
        let nice = Double(load.cpu_ticks.3 >= prev.cpu_ticks.3 ? load.cpu_ticks.3 - prev.cpu_ticks.3 : 0)

        previousCPULoad = load
        let total = user + sys + idle + nice
        guard total > 0 else { return 0.0 }

        let active = user + sys + nice
        return min(max(active / total, 0.0), 1.0)
    }

    private static func sampleRAM() -> (used: UInt64, total: UInt64) {
        var vmStat = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)

        let hostPort = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, hostPort) }

        let kr = withUnsafeMutablePointer(to: &vmStat) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(hostPort, HOST_VM_INFO64, $0, &count)
            }
        }

        let totalPhysical = ProcessInfo.processInfo.physicalMemory

        guard kr == KERN_SUCCESS else {
            return (0, totalPhysical)
        }

        var pageSize: vm_size_t = 0
        host_page_size(hostPort, &pageSize)

        let active = UInt64(vmStat.active_count) * UInt64(pageSize)
        let wired = UInt64(vmStat.wire_count) * UInt64(pageSize)
        let compressed = UInt64(vmStat.compressor_page_count) * UInt64(pageSize)
        let used = active + wired + compressed

        return (min(used, totalPhysical), totalPhysical)
    }

    private static func sampleBattery() -> (percentage: Int?, isCharging: Bool) {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else {
            return (nil, false)
        }
        guard let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef], !list.isEmpty else {
            return (nil, false)
        }

        for ps in list {
            if let desc = IOPSGetPowerSourceDescription(blob, ps)?.takeUnretainedValue() as? [String: Any] {
                var pct: Int? = nil
                var charging = false

                if let cur = desc[kIOPSCurrentCapacityKey as String] as? Int,
                   let max = desc[kIOPSMaxCapacityKey as String] as? Int, max > 0 {
                    pct = Int((Double(cur) / Double(max)) * 100.0)
                }

                if let isChargingVal = desc[kIOPSIsChargingKey as String] as? Bool {
                    charging = isChargingVal
                }

                // If battery is topped off (100%) but connected to AC, consider it charged/powered
                if !charging, let state = desc[kIOPSPowerSourceStateKey as String] as? String,
                   state == (kIOPSACPowerValue as String) {
                    let isCharged = desc[kIOPSIsChargedKey as String] as? Bool ?? false
                    if isCharged {
                        charging = true
                    }
                }

                return (pct, charging)
            }
        }

        return (nil, false)
    }
}

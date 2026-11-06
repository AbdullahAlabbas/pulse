import Foundation
import IOKit
import Darwin

/// CPU usage across all cores, measured between consecutive calls.
final class CPUSampler {
    private var previous: [UInt32] = []

    func sample() -> Double {
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        var cpuCount: natural_t = 0
        guard host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &cpuCount, &info, &infoCount) == KERN_SUCCESS,
              let info else { return 0 }
        let current = (0..<Int(infoCount)).map { UInt32(bitPattern: info[$0]) }
        vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), vm_size_t(Int(infoCount) * MemoryLayout<integer_t>.stride))
        defer { previous = current }
        guard previous.count == current.count else { return 0 }

        var busy: UInt64 = 0, total: UInt64 = 0
        for cpu in 0..<Int(cpuCount) {
            let base = cpu * Int(CPU_STATE_MAX)
            func delta(_ state: Int32) -> UInt64 { UInt64(current[base + Int(state)] &- previous[base + Int(state)]) }
            let user = delta(CPU_STATE_USER), system = delta(CPU_STATE_SYSTEM), nice = delta(CPU_STATE_NICE), idle = delta(CPU_STATE_IDLE)
            busy += user + system + nice
            total += user + system + nice + idle
        }
        return total == 0 ? 0 : Double(busy) / Double(total)
    }
}

/// Network throughput in bytes/second, measured between consecutive calls.
final class NetworkSampler {
    private var previous: (rx: UInt64, tx: UInt64, time: Date)?

    func sample() -> (down: Double, up: Double) {
        var rx: UInt64 = 0, tx: UInt64 = 0
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        if getifaddrs(&ifaddr) == 0 {
            var ptr = ifaddr
            while let p = ptr {
                let name = String(cString: p.pointee.ifa_name)
                if p.pointee.ifa_addr?.pointee.sa_family == UInt8(AF_LINK), !name.hasPrefix("lo"),
                   let data = p.pointee.ifa_data?.assumingMemoryBound(to: if_data.self) {
                    rx += UInt64(data.pointee.ifi_ibytes)
                    tx += UInt64(data.pointee.ifi_obytes)
                }
                ptr = p.pointee.ifa_next
            }
            freeifaddrs(ifaddr)
        }
        let now = Date()
        defer { previous = (rx, tx, now) }
        // Interface counters are 32-bit and wrap around; skip the sample where that happens.
        guard let prev = previous, rx >= prev.rx, tx >= prev.tx else { return (0, 0) }
        let dt = max(now.timeIntervalSince(prev.time), 0.1)
        return (Double(rx - prev.rx) / dt, Double(tx - prev.tx) / dt)
    }
}

enum SystemStats {
    static func memory() -> (used: UInt64, total: UInt64) {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        let total = ProcessInfo.processInfo.physicalMemory
        guard result == KERN_SUCCESS else { return (0, total) }
        let page = UInt64(getpagesize())
        // Same formula as Activity Monitor's "Memory Used": app memory + wired + compressed.
        let app = UInt64(stats.internal_page_count) &- min(UInt64(stats.purgeable_count), UInt64(stats.internal_page_count))
        let used = (app + UInt64(stats.wire_count) + UInt64(stats.compressor_page_count)) * page
        return (min(used, total), total)
    }

    /// GPU utilization 0...1 read from the IOAccelerator performance statistics.
    static func gpu() -> Double {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iterator) == KERN_SUCCESS else { return 0 }
        defer { IOObjectRelease(iterator) }
        var best = 0.0
        var entry = IOIteratorNext(iterator)
        while entry != 0 {
            if let perf = IORegistryEntryCreateCFProperty(entry, "PerformanceStatistics" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? [String: Any],
               let util = perf["Device Utilization %"] as? NSNumber {
                best = max(best, util.doubleValue / 100)
            }
            IOObjectRelease(entry)
            entry = IOIteratorNext(iterator)
        }
        return best
    }

    static func disk() -> (free: Int64, total: Int64) {
        let values = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey])
        return (values?.volumeAvailableCapacityForImportantUsage ?? 0, Int64(values?.volumeTotalCapacity ?? 0))
    }
}

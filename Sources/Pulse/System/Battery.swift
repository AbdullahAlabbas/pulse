import Foundation
import IOKit
import IOKit.ps

struct BatteryInfo {
    var percent = 0
    var isCharging = false
    var isPluggedIn = false
    var isFull = false
    var cycleCount = 0
    var currentMah = 0
    var maxMah = 0
    var designMah = 0
    var temperatureC = 0.0
    var voltage = 0.0
    var amperage = 0.0 // mA, negative while discharging
    var adapterWatts = 0
    var minutesLeft: Int?
    var condition = "Unknown"

    var healthPercent: Int { designMah > 0 ? Int((Double(maxMah) / Double(designMah) * 100).rounded()) : 0 }
    var watts: Double { abs(voltage * amperage / 1000) }

    var status: String {
        if isFull { return "Fully charged" }
        if isCharging { return "Charging" }
        if isPluggedIn { return "Plugged in, not charging" }
        return "On battery"
    }

    static func read() -> BatteryInfo? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        var props: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let d = props?.takeRetainedValue() as? [String: Any] else { return nil }

        func int(_ key: String) -> Int {
            guard let n = d[key] as? NSNumber else { return 0 }
            return Int(Int32(truncatingIfNeeded: n.int64Value)) // some values are signed but stored unsigned
        }
        func bool(_ key: String) -> Bool { (d[key] as? NSNumber)?.boolValue ?? false }

        var b = BatteryInfo()
        let maxCap = int("MaxCapacity")
        b.percent = maxCap > 0 ? Int((Double(int("CurrentCapacity")) / Double(maxCap) * 100).rounded()) : 0
        b.isCharging = bool("IsCharging")
        b.isPluggedIn = bool("ExternalConnected")
        b.isFull = bool("FullyCharged")
        b.cycleCount = int("CycleCount")
        b.currentMah = int("AppleRawCurrentCapacity")
        b.maxMah = int("AppleRawMaxCapacity")
        b.designMah = int("DesignCapacity")
        b.temperatureC = Double(int("Temperature")) / 100
        b.voltage = Double(int("Voltage")) / 1000
        b.amperage = Double(int("Amperage"))
        b.adapterWatts = ((d["AdapterDetails"] as? [String: Any])?["Watts"] as? NSNumber)?.intValue ?? 0

        let minutes = b.isCharging ? int("AvgTimeToFull") : int("AvgTimeToEmpty")
        if minutes > 0, minutes < 65535, !b.isFull, b.isCharging || !b.isPluggedIn { b.minutesLeft = minutes }

        if let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
           let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] {
            for source in list {
                if let desc = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                   let health = desc[kIOPSBatteryHealthKey] as? String {
                    b.condition = health == "Good" ? "Normal" : health
                }
            }
        }
        return b
    }
}

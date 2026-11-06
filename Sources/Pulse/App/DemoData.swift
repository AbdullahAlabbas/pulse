import AppKit

/// Example values for the README and marketing renders (`--demo`), so published images never show anyone's real
/// usage. Nothing here is used when Pulse runs normally.
enum DemoData {
    static let cpu = 0.23
    static let gpu = 0.12
    static let memoryUsed: UInt64 = 5_620_000_000
    static let memoryTotal: UInt64 = 8_589_934_592
    static let network = (down: 2_450_000.0, up: 184_000.0)
    static let disk = (free: Int64(182_000_000_000), total: Int64(494_000_000_000))

    /// A gentle minute of activity for the trend lines.
    static func history(around value: Double, swing: Double, seed: Double) -> [Double] {
        (0..<30).map { i in
            let t = Double(i)
            return max(0, min(1, value + swing * (sin(t / 3.1 + seed) * 0.6 + sin(t / 1.7 + seed * 2) * 0.4)))
        }
    }

    static var battery: BatteryInfo {
        var b = BatteryInfo()
        b.percent = 76
        b.cycleCount = 214
        b.maxMah = 4_210
        b.designMah = 4_382
        b.currentMah = 3_200
        b.temperatureC = 30.4
        b.voltage = 12.41
        b.amperage = -505
        b.minutesLeft = 312
        b.condition = "Normal"
        return b
    }

    static var claudeLimits: ClaudeLimits {
        ClaudeLimits(session: UsageWindow(used: 0.42, resetsAt: Date().addingTimeInterval(2 * 3600 + 10 * 60), length: 5 * 3600),
                     weekly: UsageWindow(used: 0.45, resetsAt: Date().addingTimeInterval(3 * 86_400 + 6 * 3600), length: 7 * 86_400))
    }

    static var claudeCost: ClaudeCostSummary {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let costs: [Double] = [14, 22, 31, 9, 4, 27, 35, 18, 12, 41, 26, 8, 5, 19, 33, 29, 47, 21, 11, 6, 24, 38, 30, 16, 52, 28, 13, 7, 22, 18.4]
        let days = costs.enumerated().map { i, cost in
            DailyCost(day: calendar.date(byAdding: .day, value: i - costs.count + 1, to: today)!, cost: cost, tokens: Int(cost * 1_450_000))
        }
        let total = costs.reduce(0, +)
        return ClaudeCostSummary(days: days, models: [
            ModelCost(model: "claude-opus-5-5", cost: total * 0.81, tokens: Int(total * 1_180_000), isPriced: true),
            ModelCost(model: "claude-sonnet-5", cost: total * 0.16, tokens: Int(total * 240_000), isPriced: true),
            ModelCost(model: "claude-haiku-4-5", cost: total * 0.03, tokens: Int(total * 30_000), isPriced: true),
        ])
    }

    /// Apps shown in the volume mixer. Their icons appear only if the apps are installed.
    static var audioApps: [(app: AudioApp, volume: Float)] {
        [("com.hnc.Discord", "Discord", Float(0.8)), ("com.apple.Safari", "Safari", Float(0.45))].map { bundleID, name, volume in
            // Layered app icons draw lazily, so flatten them to a bitmap or the image renderer catches them blank.
            let icon = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID).flatMap { url -> NSImage? in
                var rect = NSRect(x: 0, y: 0, width: 64, height: 64)
                return NSWorkspace.shared.icon(forFile: url.path).cgImage(forProposedRect: &rect, context: nil, hints: nil)
                    .map { NSImage(cgImage: $0, size: NSSize(width: 32, height: 32)) }
            }
            return (AudioApp(id: bundleID, name: name, icon: icon, processes: [], isPlaying: true), volume)
        }
    }
}

extension AppState {
    func showDemo() {
        cpu = DemoData.cpu
        gpu = DemoData.gpu
        (ramUsed, ramTotal) = (DemoData.memoryUsed, DemoData.memoryTotal)
        (netDown, netUp) = DemoData.network
        (diskFree, diskTotal) = DemoData.disk
        battery = DemoData.battery
        showDemoHistory(cpu: DemoData.history(around: 0.2, swing: 0.1, seed: 1),
                        gpu: DemoData.history(around: 0.1, swing: 0.07, seed: 4),
                        memory: DemoData.history(around: 0.65, swing: 0.03, seed: 2))
        mixer.showDemo()
    }
}

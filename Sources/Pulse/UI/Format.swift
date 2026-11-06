import Foundation

enum Format {
    static func percent(_ fraction: Double) -> String {
        "\(Int((fraction * 100).rounded()))%"
    }

    /// Memory sizes in binary units, as Activity Monitor shows them.
    static func bytes(_ value: Double) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(value), countStyle: .memory)
    }

    /// Disk sizes in the units Finder uses (1 GB = 1,000,000,000 bytes), in whole gigabytes.
    static func diskBytes(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowedUnits = [.useGB, .useTB]
        return formatter.string(fromByteCount: bytes).replacingOccurrences(of: #"\.\d+"#, with: "", options: .regularExpression)
    }

    static func rate(_ bytesPerSecond: Double) -> String {
        let units = ["B/s", "KB/s", "MB/s", "GB/s"]
        var value = bytesPerSecond, unit = 0
        while value >= 1000, unit < units.count - 1 { value /= 1024; unit += 1 }
        return unit == 0 ? "\(Int(value)) \(units[unit])" : String(format: value < 10 ? "%.1f %@" : "%.0f %@", value, units[unit])
    }

    /// "1h 05m", "45m", "3d 4h".
    static func duration(_ seconds: TimeInterval) -> String {
        let minutes = max(Int(seconds / 60), 0)
        if minutes >= 1440 { return "\(minutes / 1440)d \(minutes % 1440 / 60)h" }
        if minutes >= 60 { return "\(minutes / 60)h \(String(format: "%02d", minutes % 60))m" }
        return "\(minutes)m"
    }

    static func minutes(_ minutes: Int) -> String {
        duration(TimeInterval(minutes * 60))
    }

    /// "$13.74".
    static func money(_ dollars: Double) -> String {
        dollars.formatted(.currency(code: "USD"))
    }

    /// "$1,284", rounded to whole dollars.
    static func wholeMoney(_ dollars: Double) -> String {
        dollars.formatted(.currency(code: "USD").precision(.fractionLength(0)))
    }

    /// "820K", "27M", "3.4B".
    static func tokens(_ count: Int) -> String {
        count.formatted(.number.notation(.compactName).precision(.significantDigits(2)))
    }

    /// "just now", "1m ago", "2h ago".
    static func ago(_ date: Date) -> String {
        let seconds = Date().timeIntervalSince(date)
        return seconds < 45 ? "just now" : "\(duration(seconds)) ago"
    }

    /// "claude-opus-5-5" → "Opus 5.5", "claude-haiku-4-5-20251001" → "Haiku 4.5".
    static func modelName(_ id: String) -> String {
        let parts = id.replacingOccurrences(of: "claude-", with: "").split(separator: "-").map(String.init).filter { $0.count < 8 }
        guard let family = parts.first else { return id }
        let version = parts.dropFirst().joined(separator: ".")
        return family.capitalized + (version.isEmpty ? "" : " \(version)")
    }
}

import Foundation

/// One rate-limit window, such as the 5-hour session or the 7-day week.
struct UsageWindow: Equatable {
    /// Fraction of the window's quota already used, 0...1.
    let used: Double
    /// Nil until the window starts, i.e. before the first message in it.
    let resetsAt: Date?
    let length: TimeInterval

    var left: Double { min(max(1 - used, 0), 1) }

    /// How far through the window we are, 0...1.
    func elapsed(at now: Date = Date()) -> Double? {
        guard let resetsAt else { return nil }
        return min(max(1 - resetsAt.timeIntervalSince(now) / length, 0), 1)
    }

    /// How much quota would be left at an even pace. Comparing it to `left` shows whether usage is ahead or behind.
    func paceLeft(at now: Date = Date()) -> Double? {
        elapsed(at: now).map { 1 - $0 }
    }

    /// When the quota runs out if usage continues at the current rate, or nil if it lasts until the reset.
    /// Early in a window a few messages swing the projection wildly, so it waits until 15% of the window has passed.
    func runsOut(at now: Date = Date()) -> Date? {
        guard let resetsAt, let elapsed = elapsed(at: now), elapsed >= 0.15, used > 0 else { return nil }
        let perSecond = used / (elapsed * length)
        let date = now.addingTimeInterval(left / perSecond)
        return date < resetsAt ? date : nil
    }
}

/// Pay-as-you-go usage beyond the plan, in dollars.
struct ExtraUsage: Equatable {
    let used: Double
    let limit: Double
}

struct ClaudeLimits: Equatable {
    var session: UsageWindow?
    var weekly: UsageWindow?
    var weeklyOpus: UsageWindow?
    var weeklySonnet: UsageWindow?
    var extra: ExtraUsage?
}

enum ClaudeAPIError: Error {
    case unauthorized
    case rateLimited
    case server(Int)
    case network(Error)
    case invalidResponse
}

/// Anthropic's OAuth usage endpoints, the same ones Claude Code's `/usage` command reads.
enum ClaudeUsageAPI {
    private static let baseURL = URL(string: "https://api.anthropic.com/api/oauth/")!

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: config)
    }()

    static func limits(token: String, userAgent: String) async throws -> ClaudeLimits {
        let json = try await get("usage", token: token, userAgent: userAgent)

        func window(_ key: String, hours: Double) -> UsageWindow? {
            guard let window = json[key] as? [String: Any] else { return nil }
            let used = (window["utilization"] as? NSNumber)?.doubleValue ?? 0
            return UsageWindow(used: used / 100, resetsAt: (window["resets_at"] as? String).flatMap(parseDate), length: hours * 3600)
        }

        var extra: ExtraUsage?
        if let e = json["extra_usage"] as? [String: Any], e["is_enabled"] as? Bool == true,
           let used = (e["used_credits"] as? NSNumber)?.doubleValue,
           let limit = (e["monthly_limit"] as? NSNumber)?.doubleValue {
            extra = ExtraUsage(used: used / 100, limit: limit / 100) // the API reports cents
        }

        return ClaudeLimits(session: window("five_hour", hours: 5), weekly: window("seven_day", hours: 168),
                            weeklyOpus: window("seven_day_opus", hours: 168), weeklySonnet: window("seven_day_sonnet", hours: 168),
                            extra: extra)
    }

    static func email(token: String, userAgent: String) async -> String? {
        guard let json = try? await get("profile", token: token, userAgent: userAgent) else { return nil }
        let account = json["account"] as? [String: Any] ?? json
        return ["email_address", "emailAddress", "email"].lazy.compactMap { account[$0] as? String }.first
    }

    private static func get(_ path: String, token: String, userAgent: String) async throws -> [String: Any] {
        var request = URLRequest(url: baseURL.appendingPathComponent(path), timeoutInterval: 20)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta")
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")

        let data: Data, response: URLResponse
        do { (data, response) = try await session.data(for: request) } catch { throw ClaudeAPIError.network(error) }

        switch (response as? HTTPURLResponse)?.statusCode ?? 0 {
        case 200:
            guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw ClaudeAPIError.invalidResponse }
            return json
        case 401, 403: throw ClaudeAPIError.unauthorized
        case 429: throw ClaudeAPIError.rateLimited
        case let code: throw ClaudeAPIError.server(code)
        }
    }

    static func parseDate(_ string: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: string) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: string)
    }
}

enum ClaudeCLI {
    /// Anthropic's usage endpoint expects Claude Code's user agent, so report the installed version when we can find it.
    static func userAgent() -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let candidates = ["\(home)/.local/bin/claude", "\(home)/.claude/local/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude"]
        for path in candidates where FileManager.default.isExecutableFile(atPath: path) {
            let output = Shell.run(path, ["--version"])
            if let version = output.split(separator: " ").first, version.first?.isNumber == true {
                return "claude-code/\(version)"
            }
        }
        return "claude-code/2.1.0"
    }
}

import Foundation

/// Claude plan limits from Anthropic plus estimated cost from local logs, refreshed on demand.
@MainActor
final class ClaudeStore: ObservableObject {
    enum Problem: Equatable {
        case notSignedIn
        case loginExpired
        case rateLimited
        case failed(String)

        var message: String {
            switch self {
            case .notSignedIn: "Sign in to Claude Code to see your plan limits."
            case .loginExpired: "Your Claude Code login expired. Open Claude Code once to renew it."
            case .rateLimited: "Anthropic is limiting requests. Pulse will try again shortly."
            case .failed(let reason): "Couldn't update: \(reason)"
            }
        }
    }

    @Published private(set) var limits: ClaudeLimits?
    @Published private(set) var cost: ClaudeCostSummary?
    @Published private(set) var email: String?
    @Published private(set) var plan: String?
    @Published private(set) var updatedAt: Date?
    @Published private(set) var problem: Problem?
    @Published private(set) var isRefreshing = false

    static let enabledKey = "claudeEnabled"
    static var isEnabled: Bool { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }

    private var credentials: ClaudeCredentials?
    private var userAgent: String?
    private let scanner = ClaudeCostScanner()

    /// Example values for demo renders.
    func showDemo() {
        limits = DemoData.claudeLimits
        cost = DemoData.claudeCost
        plan = "max"
        updatedAt = Date()
        problem = nil
    }

    /// Refreshes unless the last update is under a minute old. `force` always refreshes (⌘R).
    func refresh(force: Bool = false) {
        guard Self.isEnabled, !isRefreshing else { return }
        if !force, let updatedAt, Date().timeIntervalSince(updatedAt) < 60 { return }
        isRefreshing = true
        Task {
            async let scannedCost = scanner.scan()
            await refreshLimits()
            cost = await scannedCost
            isRefreshing = false
        }
    }

    private func refreshLimits() async {
        if userAgent == nil {
            userAgent = await Task.detached { ClaudeCLI.userAgent() }.value
        }
        // Claude Code renews its own login; re-read it whenever ours is missing or stale.
        if credentials?.isExpired ?? true {
            credentials = await Task.detached { ClaudeCredentials.load() }.value
        }
        guard let credentials, let userAgent else { problem = .notSignedIn; return }
        guard !credentials.isExpired else { problem = .loginExpired; return }
        plan = credentials.plan

        do {
            limits = try await ClaudeUsageAPI.limits(token: credentials.accessToken, userAgent: userAgent)
            if email == nil { email = await ClaudeUsageAPI.email(token: credentials.accessToken, userAgent: userAgent) }
            updatedAt = Date()
            problem = nil
        } catch ClaudeAPIError.unauthorized {
            self.credentials = nil
            problem = .loginExpired
        } catch ClaudeAPIError.rateLimited {
            problem = .rateLimited
        } catch ClaudeAPIError.server(let code) {
            problem = .failed("Anthropic returned error \(code).")
        } catch {
            problem = .failed("Check your internet connection.")
        }
    }
}

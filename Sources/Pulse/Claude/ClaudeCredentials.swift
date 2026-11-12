import Foundation
import Security

/// The OAuth login that Claude Code saves on this Mac. Pulse only reads it; it never refreshes or rewrites it,
/// so it can't sign Claude Code out.
struct ClaudeCredentials {
    let accessToken: String
    let expiresAt: Date?
    let plan: String?

    var isExpired: Bool { expiresAt.map { $0 <= Date() } ?? false }

    /// Reads the Keychain item Claude Code creates, through `/usr/bin/security` first: Claude Code saves the item with
    /// that tool, so the item already trusts it and macOS doesn't ask. Reading it directly makes macOS ask again
    /// whenever Claude Code rewrites the item after refreshing its login, so that is only the fallback.
    /// Falls back to `~/.claude/.credentials.json`, which Claude Code uses when the Keychain isn't available.
    static func load() -> ClaudeCredentials? {
        loadReporting().credentials
    }

    /// Like `load()`, but also returns the Keychain status code, for `Pulse --check-claude`.
    static func loadReporting() -> (credentials: ClaudeCredentials?, keychainStatus: OSStatus) {
        if let data = readWithSecurityTool(), let credentials = parse(data) {
            return (credentials, errSecSuccess)
        }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "Claude Code-credentials",
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecSuccess, let data = result as? Data, let credentials = parse(data) {
            return (credentials, status)
        }
        let file = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/.credentials.json")
        return ((try? Data(contentsOf: file)).flatMap(parse), status)
    }

    /// Only stdout is read: the password is printed there, and nothing on stderr is needed.
    private static func readWithSecurityTool() -> Data? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        p.arguments = ["find-generic-password", "-s", "Claude Code-credentials", "-w"]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return p.terminationStatus == 0 ? data : nil
    }

    private static func parse(_ data: Data) -> ClaudeCredentials? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let oauth = json["claudeAiOauth"] as? [String: Any],
              let token = oauth["accessToken"] as? String, !token.isEmpty else { return nil }
        let expiresAt = (oauth["expiresAt"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue / 1000) }
        return ClaudeCredentials(accessToken: token, expiresAt: expiresAt, plan: oauth["subscriptionType"] as? String)
    }
}

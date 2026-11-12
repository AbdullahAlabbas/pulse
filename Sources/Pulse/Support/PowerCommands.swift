import Foundation

/// The few `pmset` commands Pulse runs as root, and an optional sudoers rule that lets the current user run exactly
/// these without a password. Without the rule each one goes through the macOS password prompt, which can't remember
/// the password. The rule is off until the user turns it on in Settings, and turning it off deletes it.
enum PowerCommands {
    static let disableLidSleep = "/usr/bin/pmset -a disablesleep 1"
    static let enableLidSleep = "/usr/bin/pmset -a disablesleep 0"
    static let dimOnBattery = "/usr/bin/pmset -b lessbright 1"
    static let steadyOnBattery = "/usr/bin/pmset -b lessbright 0"
    private static let all = [disableLidSleep, enableLidSleep, dimOnBattery, steadyOnBattery]

    private static let rulePath = "/etc/sudoers.d/pulse"
    /// sudo ignores files in sudoers.d whose names contain a dot, so the rule is checked here before it goes live.
    private static let stagingPath = "/etc/sudoers.d/.pulse-staging"

    static var ruleInstalled: Bool { FileManager.default.fileExists(atPath: rulePath) }

    /// Runs one of the commands above. Returns false if it failed or the password prompt was cancelled.
    static func run(_ command: String) -> Bool {
        precondition(all.contains(command))
        if ruleInstalled, runWithoutPassword(command) { return true }
        return Shell.runAsAdmin(command)
    }

    /// Asks for the administrator password once. Returns false if cancelled or the rule couldn't be installed.
    static func installRule() -> Bool {
        // The name goes into the sudoers file and a shell command, so only allow characters that are safe in both.
        let user = NSUserName()
        guard !user.isEmpty, user.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "._-".contains($0)) })
        else { return false }
        let rule = "\(user) ALL=(root) NOPASSWD: " + all.joined(separator: ", ")
        // Written by the root shell into root-owned files only, so nothing can swap the file between the check and the move.
        let script = "/usr/bin/printf '%s\\\\n' '# Added by Pulse. Turn off in Pulse Settings, or delete this file.' '\(rule)' > \(stagingPath)"
            + " && /bin/chmod 0440 \(stagingPath) && /usr/sbin/visudo -cqf \(stagingPath)"
            + " && /bin/mv \(stagingPath) \(rulePath) || { /bin/rm -f \(stagingPath); exit 1; }"
        return Shell.runAsAdmin(script) && ruleInstalled
    }

    /// Asks for the administrator password once. Returns false if cancelled.
    static func removeRule() -> Bool {
        Shell.runAsAdmin("/bin/rm -f \(rulePath)") && !ruleInstalled
    }

    private static func runWithoutPassword(_ command: String) -> Bool {
        let parts = command.split(separator: " ").map(String.init)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/sudo")
        p.arguments = ["-n"] + parts
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return false }
        p.waitUntilExit()
        return p.terminationStatus == 0
    }
}

import Foundation

/// Small helpers for running command-line tools and AppleScript.
enum Shell {
    @discardableResult
    static func run(_ path: String, _ args: [String]) -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        try? p.run()
        p.waitUntilExit()
        return String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
    }

    /// Runs a command as root through the standard macOS password prompt. Returns false if cancelled.
    /// Only pass fixed commands: the text is placed inside an AppleScript string without escaping.
    static func runAsAdmin(_ command: String) -> Bool {
        var error: NSDictionary?
        NSAppleScript(source: "do shell script \"\(command)\" with administrator privileges")?.executeAndReturnError(&error)
        return error == nil
    }

    @discardableResult
    static func appleScript(_ source: String) -> NSAppleEventDescriptor? {
        var error: NSDictionary?
        let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
        if let error { NSLog("Pulse AppleScript error: \(error)") }
        return error == nil ? result : nil
    }
}

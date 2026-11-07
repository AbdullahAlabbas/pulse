import Foundation

/// Hides the Dock and menu bar everywhere, remembering the previous settings so they can be restored exactly.
enum MovieMode {
    private static let savedKey = "movieModeSaved"

    /// System Settings → Menu Bar → "Automatically hide and show the menu bar" lives in Control Center's preferences.
    /// On macOS 26, 0 means Always and 3 means Never. Without it, the scripting switch below only hides the menu bar
    /// on the desktop.
    private static let menuBarDomain = "com.apple.controlcenter" as CFString
    private static let menuBarOptionKey = "AutoHideMenuBarOption" as CFString
    private static let alwaysHide = 0
    /// A separate global setting that keeps the menu bar visible in full-screen apps, overriding the option above.
    private static let visibleInFullScreenKey = "AppleMenuBarVisibleInFullscreen" as CFString

    static var isOn: Bool { saved != nil }

    static func enable() {
        guard !isOn else { return }
        let previousOption = CFPreferencesCopyAppValue(menuBarOptionKey, menuBarDomain) as? Int
        let previousFullScreen = CFPreferencesCopyAppValue(visibleInFullScreenKey, kCFPreferencesAnyApplication) as? Bool
        var saved: [String: Any] = [
            "dock": scriptedBool("autohide") ?? false,
            "menuBar": scriptedBool("autohide menu bar") ?? false,
        ]
        if let previousOption { saved["menuBarOption"] = previousOption }
        if let previousFullScreen { saved["visibleInFullScreen"] = previousFullScreen }

        setMenuBarOption(alwaysHide)
        setVisibleInFullScreen(false)
        guard apply(dock: true, menuBar: true) else {
            setMenuBarOption(previousOption)
            setVisibleInFullScreen(previousFullScreen)
            return
        }
        UserDefaults.standard.set(saved, forKey: savedKey)
    }

    static func disable() {
        guard let saved else { return }
        setMenuBarOption(saved["menuBarOption"] as? Int)
        setVisibleInFullScreen(saved["visibleInFullScreen"] as? Bool)
        apply(dock: saved["dock"] as? Bool ?? false, menuBar: saved["menuBar"] as? Bool ?? false)
        UserDefaults.standard.removeObject(forKey: savedKey)
    }

    /// Earlier versions saved `[dock, menuBar]` as an array.
    private static var saved: [String: Any]? {
        if let dict = UserDefaults.standard.dictionary(forKey: savedKey) { return dict }
        if let old = UserDefaults.standard.array(forKey: savedKey) as? [Bool], old.count == 2 {
            return ["dock": old[0], "menuBar": old[1]]
        }
        return nil
    }

    private static func scriptedBool(_ property: String) -> Bool? {
        Shell.appleScript("tell application \"System Events\" to get \(property) of dock preferences")?.booleanValue
    }

    /// Setting these through System Events applies them immediately, unlike writing the preferences directly.
    @discardableResult
    private static func apply(dock: Bool, menuBar: Bool) -> Bool {
        Shell.appleScript("""
            tell application "System Events" to tell dock preferences
                set autohide to \(dock)
                set autohide menu bar to \(menuBar)
            end tell
            """) != nil
    }

    /// Writes the global full-screen setting, or removes it to go back to the system default (hidden).
    private static func setVisibleInFullScreen(_ value: Bool?) {
        CFPreferencesSetAppValue(visibleInFullScreenKey, value.map { $0 as CFBoolean }, kCFPreferencesAnyApplication)
        CFPreferencesAppSynchronize(kCFPreferencesAnyApplication)
    }

    /// Writes the menu bar option, or removes it to go back to the system default.
    private static func setMenuBarOption(_ value: Int?) {
        CFPreferencesSetAppValue(menuBarOptionKey, value.map { $0 as CFNumber }, menuBarDomain)
        CFPreferencesAppSynchronize(menuBarDomain)
    }
}

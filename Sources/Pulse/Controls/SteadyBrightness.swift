import Foundation
import ObjectiveC

/// The settings that make macOS change the screen brightness on its own.
///
/// Dimming on battery is a `pmset` setting, so Pulse can turn it off (with the administrator password).
/// Auto-brightness and True Tone can only be changed by System Settings; Pulse reads them through Apple's private
/// CoreBrightness clients so it can point the user there when one of them is on.
enum SteadyBrightness {
    /// `pmset`'s `lessbright` for battery power: slightly dim the display when unplugged.
    static var dimsOnBattery: Bool {
        var inBatterySection = false
        for line in Shell.run("/usr/bin/pmset", ["-g", "custom"]).split(separator: "\n") {
            if line.hasSuffix("Power:") { inBatterySection = line.hasPrefix("Battery") }
            let parts = line.split(separator: " ")
            if inBatterySection, parts.first == "lessbright" { return parts.last == "1" }
        }
        return false
    }

    /// Returns false if the password prompt was cancelled.
    static func setDimsOnBattery(_ on: Bool) -> Bool {
        PowerCommands.run(on ? PowerCommands.dimOnBattery : PowerCommands.steadyOnBattery)
    }

    /// "Automatically adjust brightness" in System Settings → Displays, or nil if it can't be read.
    static var autoBrightness: Bool? {
        guard let client = makeClient("BrightnessSystemClient"),
              let value = client.perform(NSSelectorFromString("copyPropertyForKey:"), with: "DisplayBrightnessAuto")?
                .takeRetainedValue() as? NSNumber else { return nil }
        return value.boolValue
    }

    /// True Tone, or nil if this Mac doesn't have it.
    static var trueTone: Bool? {
        guard let client = makeClient("CBTrueToneClient") else { return nil }
        return boolProperty("supported", of: client) == true ? boolProperty("enabled", of: client) : nil
    }

    static let displaySettingsURL = URL(string: "x-apple.systempreferences:com.apple.Displays-Settings.extension")!

    private static func makeClient(_ className: String) -> NSObject? {
        _ = dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_LAZY)
        return (NSClassFromString(className) as? NSObject.Type)?.init()
    }

    private static func boolProperty(_ name: String, of object: NSObject) -> Bool? {
        let selector = NSSelectorFromString(name)
        guard object.responds(to: selector), let imp = class_getMethodImplementation(type(of: object), selector) else { return nil }
        typealias Getter = @convention(c) (AnyObject, Selector) -> Bool
        return unsafeBitCast(imp, to: Getter.self)(object, selector)
    }
}

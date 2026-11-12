import Foundation
import IOKit.pwr_mgt

/// Holds IOKit power assertions so the display and system stay awake.
final class AwakeAssertion {
    private var ids: [IOPMAssertionID] = []
    private let name: String
    private let types: [String]

    init(name: String, types: [String]) {
        self.name = name
        self.types = types
    }

    var isOn: Bool { !ids.isEmpty }

    func start() {
        guard ids.isEmpty else { return }
        for type in types {
            var id: IOPMAssertionID = 0
            if IOPMAssertionCreateWithName(type as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn), name as CFString, &id) == kIOReturnSuccess {
                ids.append(id)
            }
        }
    }

    func stop() {
        ids.forEach { IOPMAssertionRelease($0) }
        ids.removeAll()
    }
}

/// Closing the lid normally sleeps the Mac even with power assertions held. `pmset disablesleep` stops that,
/// and needs administrator rights.
enum LidSleep {
    /// True when `pmset disablesleep` is on, i.e. closing the lid won't sleep the Mac.
    static var isDisabled: Bool {
        Shell.run("/usr/bin/pmset", ["-g"]).split(separator: "\n").contains {
            $0.contains("SleepDisabled") && $0.trimmingCharacters(in: .whitespaces).hasSuffix("1")
        }
    }

    static func setDisabled(_ disabled: Bool) -> Bool {
        PowerCommands.run(disabled ? PowerCommands.disableLidSleep : PowerCommands.enableLidSleep)
    }
}

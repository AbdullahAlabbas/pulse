import SwiftUI
import AppKit

enum MenuBarItems {
    static let cpu = "menuBarShowsCPU"
    static let gpu = "menuBarShowsGPU"
    static let memory = "menuBarShowsMemory"
    static let claude = "menuBarShowsClaude"

    static func isShown(_ key: String) -> Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? true
    }
}

struct SettingsView: View {
    @ObservedObject var state: AppState
    @AppStorage(MenuBarItems.cpu) private var showCPU = true
    @AppStorage(MenuBarItems.gpu) private var showGPU = true
    @AppStorage(MenuBarItems.memory) private var showMemory = true
    @AppStorage(MenuBarItems.claude) private var showClaude = true
    @AppStorage(ClaudeStore.enabledKey) private var claudeEnabled = true
    @State private var dimsOnBattery = SteadyBrightness.dimsOnBattery
    @State private var autoBrightness = SteadyBrightness.autoBrightness
    @State private var trueTone = SteadyBrightness.trueTone

    var body: some View {
        Form {
            Section {
                Toggle("Open at login", isOn: $state.launchAtLogin)
            }

            Section("Menu bar") {
                Toggle("CPU", isOn: $showCPU)
                Toggle("GPU", isOn: $showGPU)
                Toggle("Memory", isOn: $showMemory)
                Toggle("Claude (cactus and session)", isOn: $showClaude).disabled(!claudeEnabled)
            }

            Section {
                Toggle("Show Claude usage", isOn: $claudeEnabled)
            } header: {
                Text("Claude")
            } footer: {
                Text("Uses the Claude Code login saved in your Keychain. Costs are estimated from Claude Code's logs on this Mac at API prices.")
                    .foregroundStyle(.secondary)
            }

            Section {
                Toggle("Keep brightness steady", isOn: Binding(
                    get: { !dimsOnBattery },
                    set: { steady in
                        _ = SteadyBrightness.setDimsOnBattery(!steady)
                        dimsOnBattery = SteadyBrightness.dimsOnBattery
                    }))
                if autoBrightness == true || trueTone == true {
                    HStack {
                        Text([autoBrightness == true ? "Auto-brightness" : nil, trueTone == true ? "True Tone" : nil]
                            .compactMap { $0 }.joined(separator: " and ") + " still change the screen with the room's light.")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Display Settings…") { NSWorkspace.shared.open(SteadyBrightness.displaySettingsURL) }
                    }
                }
            } header: {
                Text("Display")
            } footer: {
                Text("Stops macOS from dimming the screen on battery. Asks for your administrator password. The screen still dims briefly before it turns off when idle; Keep Awake prevents that.")
                    .foregroundStyle(.secondary)
            }

            Section {
                Toggle("Also keep awake with the lid closed", isOn: $state.keepAwakeWithLidClosed)
            } header: {
                Text("Keep Awake")
            } footer: {
                Text("Asks for your administrator password each time Keep Awake turns on.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear {
            // Re-read in case they were changed in System Settings since the window last opened.
            dimsOnBattery = SteadyBrightness.dimsOnBattery
            autoBrightness = SteadyBrightness.autoBrightness
            trueTone = SteadyBrightness.trueTone
        }
        .frame(width: 420)
        .fixedSize()
    }
}

@MainActor
final class SettingsWindowController {
    private var window: NSWindow?

    func show(state: AppState) {
        if window == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(state: state)))
            window.title = "Pulse Settings"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            self.window = window
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

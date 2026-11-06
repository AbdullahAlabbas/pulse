import SwiftUI
import AppKit

enum PanelTab: Int {
    case mac, claude
}

struct PanelView: View {
    @EnvironmentObject var state: AppState
    @EnvironmentObject var claude: ClaudeStore
    @AppStorage("panelTab") private var tab = PanelTab.mac.rawValue
    @AppStorage(ClaudeStore.enabledKey) private var claudeEnabled = true
    let openSettings: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Header(tab: claudeEnabled ? $tab : nil, openSettings: openSettings)
            if let notice = state.notice {
                NoticeView(text: notice, buttonTitle: nil) { state.notice = nil }
            }
            if state.lidSleepStuck {
                NoticeView(text: "Lid sleep is still off from a previous session.", buttonTitle: "Turn back on") { state.restoreLidSleep() }
            }
            Group {
                if claudeEnabled && tab == PanelTab.claude.rawValue {
                    ClaudeTab(claude: claude)
                } else {
                    StatsSection()
                    ControlsSection()
                    BatterySection()
                    SoundSection(mixer: state.mixer)
                }
            }
            .transaction { $0.animation = nil } // only the tab highlight animates; the content swaps instantly
        }
        .padding(12)
        .frame(width: 340)
        .background(alignment: .topLeading) {
            // ⌘Q quits and ⌘, opens Settings while the panel is open.
            Button("") { NSApp.terminate(nil) }.keyboardShortcut("q").hidden()
            Button("") { openSettings() }.keyboardShortcut(",").hidden()
        }
    }
}

private struct Header: View {
    @EnvironmentObject var state: AppState
    @Environment(\.isStaticRender) private var isStaticRender
    let tab: Binding<Int>?
    let openSettings: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            if let mascot = Bundle.main.image(forResource: "Mascot") {
                Image(nsImage: mascot).resizable().frame(width: 24, height: 24)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            VStack(alignment: .leading, spacing: 0) {
                Text("Pulse").font(.system(size: 13, weight: .semibold))
                Text("Up \(Format.duration(ProcessInfo.processInfo.systemUptime))")
                    .font(.system(size: 10)).foregroundStyle(.secondary)
            }
            Spacer()
            if let tab {
                TabSwitch(options: ["Mac", "Claude"], selection: tab)
            }
            if isStaticRender {
                Image(systemName: "ellipsis.circle").font(.system(size: 15)).foregroundStyle(.secondary) // menus can't be drawn into an image
            } else {
                Menu {
                    Button("Settings…", action: openSettings).keyboardShortcut(",")
                    Toggle("Open at Login", isOn: $state.launchAtLogin)
                    Divider()
                    Button("Quit Pulse") { NSApp.terminate(nil) }.keyboardShortcut("q")
                } label: {
                    Image(systemName: "ellipsis.circle").font(.system(size: 15))
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("More")
            }
        }
        .padding(.horizontal, 4)
    }
}

struct NoticeView: View {
    let text: String
    let buttonTitle: String?
    let action: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.warning)
            Text(text).font(.system(size: 11)).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if let buttonTitle {
                Button(buttonTitle, action: action).controlSize(.small)
            } else {
                Button(action: action) { Image(systemName: "xmark") }
                    .buttonStyle(.plain).foregroundStyle(.secondary).help("Dismiss")
            }
        }
        .padding(10)
        .background(Theme.warning.opacity(0.12), in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
    }
}

// MARK: - Stats

private struct StatsSection: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                StatTile(label: "CPU", value: Format.percent(state.cpu), history: state.cpuHistory)
                StatTile(label: "GPU", value: Format.percent(state.gpu), history: state.gpuHistory)
                StatTile(label: "Memory", value: Format.bytes(Double(state.ramUsed)), history: state.ramHistory)
                    .help("\(Format.bytes(Double(state.ramUsed))) of \(Format.bytes(Double(state.ramTotal))) used")
            }
            Card(padding: 10) {
                HStack {
                    Caption(text: "↓ \(Format.rate(state.netDown))   ↑ \(Format.rate(state.netUp))")
                    Spacer()
                    if diskUsed >= 0.9 {
                        Caption(text: "\(Format.diskBytes(state.diskFree)) free on disk", color: Theme.critical, icon: "exclamationmark.triangle.fill")
                            .help("Your disk is almost full")
                    } else {
                        Caption(text: "\(Format.diskBytes(state.diskFree)) free on disk")
                    }
                }
                .padding(.horizontal, 2)
            }
        }
    }

    private var diskUsed: Double { 1 - Double(state.diskFree) / Double(max(state.diskTotal, 1)) }
}

private struct StatTile: View {
    let label: String
    let value: String
    let history: [Double]

    var body: some View {
        Card(padding: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(label).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                Text(value).font(.system(size: 15, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
                    .rollingNumber(value)
                Sparkline(values: history, maxValue: 1).frame(height: 20).padding(.top, 3)
            }
        }
    }
}

// MARK: - Controls

private struct ControlsSection: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        Card(padding: 12) {
            HStack(spacing: 4) {
                RoundControl(icon: "cup.and.saucer.fill", title: "Keep Awake", isOn: state.keepAwake) { state.setKeepAwake(!state.keepAwake) }
                    .help(state.keepAwake ? (state.lidSleepDisabled ? "On: the screen stays on, even with the lid closed" : "On: the screen stays on and won't lock")
                                          : "Keep the screen on and stop it from locking")
                RoundControl(icon: "film.fill", title: "Movie", isOn: state.movieMode) { state.setMovieMode(!state.movieMode) }
                    .help("Hide the Dock and menu bar and keep the screen on")
                RoundControl(icon: "computermouse.fill", title: "Mouse Scroll", isOn: state.scrollInvert) { state.setScrollInvert(!state.scrollInvert) }
                    .help(state.scrollInvert ? "On: mouse scrolling is reversed. The trackpad is not affected." : "Reverse scrolling for a wheel mouse only")
                RoundControl(icon: "sparkles", title: "Clean", isOn: state.cleaning.isOn) { state.startCleaning() }
                    .help("Lock the keyboard and trackpad so you can wipe them. Hold both ⌘ keys to unlock.")
            }
        }
    }
}

// MARK: - Battery

private struct BatterySection: View {
    @EnvironmentObject var state: AppState
    @State private var showDetails = false

    var body: some View {
        if let b = state.battery {
            Card {
                VStack(alignment: .leading, spacing: 10) {
                    Button {
                        withAnimation(.easeOut(duration: 0.15)) { showDetails.toggle() }
                    } label: {
                        HStack(spacing: 12) {
                            BatteryIcon(fraction: Double(b.percent) / 100, color: color(for: b), isCharging: b.isCharging)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack {
                                    HStack(spacing: 4) {
                                        if let warning = lowWarning(b) {
                                            Image(systemName: "exclamationmark.triangle.fill")
                                            Text("\(b.percent)% · \(warning)")
                                        } else {
                                            Text("\(b.percent)% · \(b.status)")
                                        }
                                    }
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(lowWarning(b) == nil ? Color.primary : color(for: b))
                                    Spacer()
                                    if let left = timeLeft(b) { Caption(text: left) }
                                }
                                Caption(text: "Health \(b.healthPercent)% · \(b.cycleCount) cycles · \(String(format: "%.0f", b.temperatureC))°C · \(String(format: "%.1f", b.watts)) W")
                            }
                            Image(systemName: "chevron.down")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .rotationEffect(.degrees(showDetails ? 180 : 0))
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(showDetails ? "Hide battery details" : "Show battery details")

                    if showDetails {
                        Divider()
                        Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 8) {
                            GridRow {
                                Metric(label: "Condition", value: b.condition)
                                Metric(label: "Charger", value: b.isPluggedIn && b.adapterWatts > 0 ? "\(b.adapterWatts) W" : "Not connected")
                                Metric(label: "Voltage", value: String(format: "%.2f V", b.voltage))
                            }
                            GridRow {
                                Metric(label: "Charge now", value: "\(b.currentMah) mAh")
                                Metric(label: "Full charge", value: "\(b.maxMah) mAh")
                                Metric(label: "When new", value: "\(b.designMah) mAh")
                            }
                        }
                    }
                }
            }
        }
    }

    private func lowWarning(_ b: BatteryInfo) -> String? {
        guard !b.isPluggedIn else { return nil }
        return b.percent <= 10 ? "Very low" : b.percent <= 20 ? "Low" : nil
    }

    private func color(for b: BatteryInfo) -> Color {
        if b.isCharging || b.isFull { return Theme.good }
        if !b.isPluggedIn, b.percent <= 10 { return Theme.critical }
        if !b.isPluggedIn, b.percent <= 20 { return Theme.warning }
        return Theme.accent
    }

    private func timeLeft(_ b: BatteryInfo) -> String? {
        b.minutesLeft.map { b.isCharging ? "\(Format.minutes($0)) to full" : "\(Format.minutes($0)) left" }
    }
}

// MARK: - Sound

private struct SoundSection: View {
    @ObservedObject var mixer: VolumeMixer

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                VolumeRow(icon: Image(systemName: "speaker.wave.2.fill"), name: mixer.outputName,
                          value: Binding(get: { mixer.mainVolume }, set: { mixer.setMainVolume($0) }))
                if !mixer.apps.isEmpty { Divider() }
                ForEach(mixer.apps) { app in
                    VolumeRow(icon: app.icon.map(Image.init(nsImage:)) ?? Image(systemName: "app.fill"), name: app.name,
                              value: Binding(get: { mixer.volume(for: app.id) }, set: { mixer.setVolume($0, for: app.id) }),
                              dimmed: !app.isPlaying)
                }
                if let error = mixer.error {
                    Caption(text: error, color: Theme.critical, icon: "exclamationmark.triangle.fill")
                }
            }
        }
    }
}

private struct VolumeRow: View {
    let icon: Image
    let name: String
    @Binding var value: Float
    var dimmed = false
    @State private var beforeMute: Float = 1

    var body: some View {
        HStack(spacing: 8) {
            Button {
                if value > 0 { beforeMute = value; value = 0 } else { value = beforeMute > 0 ? beforeMute : 1 }
            } label: {
                icon.resizable().scaledToFit().frame(width: 16, height: 16)
                    .foregroundStyle(.secondary)
                    .opacity(value == 0 ? 0.4 : 1)
            }
            .buttonStyle(.plain)
            .help(value == 0 ? "Unmute \(name)" : "Mute \(name)")
            Text(name).font(.system(size: 12)).lineLimit(1).frame(width: 74, alignment: .leading)
            PillSlider(value: $value)
            Text(value == 0 ? "Off" : "\(Int((value * 100).rounded()))")
                .font(.system(size: 11).monospacedDigit()).foregroundStyle(.secondary)
                .frame(width: 24, alignment: .trailing)
        }
        .opacity(dimmed ? 0.5 : 1)
    }
}

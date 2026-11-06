import AppKit
import CoreAudio
import AudioToolbox

/// Returns the app a helper process belongs to, e.g. Safari for its WebKit audio process. This is a private libSystem
/// function, but it's the only way to group audio from helpers under the app the user sees.
@_silgen_name("responsibility_get_pid_responsible_for_pid")
private func responsiblePID(_ pid: pid_t) -> pid_t

struct AudioApp: Identifiable {
    let id: String // bundle identifier of the app responsible for the audio
    let name: String
    let icon: NSImage?
    var processes: [AudioObjectID]
    var isPlaying: Bool
}

final class VolumeMixer: ObservableObject {
    @Published private(set) var apps: [AudioApp] = []
    @Published private(set) var volumes: [String: Float]
    @Published var mainVolume: Float = 0
    @Published private(set) var outputName = "Output"
    @Published private(set) var error: String?

    private var taps: [String: AppTap] = [:]
    private var outputDevice = CA.defaultOutput
    private let volumesKey = "appVolumes"

    init() {
        volumes = UserDefaults.standard.dictionary(forKey: volumesKey) as? [String: Float] ?? [:]
        var addr = CA.address(kAudioHardwarePropertyDefaultOutputDevice)
        AudioObjectAddPropertyListenerBlock(CA.system, &addr, .main) { [weak self] _, _ in self?.outputChanged() }
    }

    func volume(for id: String) -> Float { volumes[id] ?? 1 }

    func setVolume(_ value: Float, for id: String) {
        volumes[id] = value == 1 ? nil : value
        UserDefaults.standard.set(volumes, forKey: volumesKey)
        apply(to: id)
    }

    func setMainVolume(_ value: Float) {
        mainVolume = value
        CA.set(outputDevice, kAudioHardwareServiceDeviceProperty_VirtualMainVolume, scope: kAudioDevicePropertyScopeOutput, Float32(value))
    }

    func refresh() {
        let name = CA.string(outputDevice, kAudioObjectPropertyName) ?? "Output"
        outputName = name.hasSuffix("Speakers") ? "Speakers" : name // "MacBook Air Speakers" → "Speakers"
        mainVolume = CA.get(outputDevice, kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                            scope: kAudioDevicePropertyScopeOutput, Float32(0)) ?? 0

        let me = getpid()
        var grouped: [String: AudioApp] = [:]
        for object in CA.objects(CA.system, kAudioHardwarePropertyProcessObjectList) {
            guard let pid = CA.get(object, kAudioProcessPropertyPID, pid_t(-1)), pid > 0, pid != me else { continue }
            let playing = (CA.get(object, kAudioProcessPropertyIsRunningOutput, UInt32(0)) ?? 0) != 0
            let owner = NSRunningApplication(processIdentifier: responsiblePID(pid)) ?? NSRunningApplication(processIdentifier: pid)
            guard let owner, let bundleID = owner.bundleIdentifier ?? CA.string(object, kAudioProcessPropertyBundleID),
                  owner.processIdentifier != me else { continue }
            if var existing = grouped[bundleID] {
                existing.processes.append(object)
                existing.isPlaying = existing.isPlaying || playing
                grouped[bundleID] = existing
            } else {
                grouped[bundleID] = AudioApp(id: bundleID, name: owner.localizedName ?? bundleID, icon: owner.icon,
                                             processes: [object], isPlaying: playing)
            }
        }

        // Show apps that are playing, plus any whose volume has been changed.
        let visible = grouped.values.filter { $0.isPlaying || volumes[$0.id] != nil || taps[$0.id] != nil }
        let newApps = visible.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        if newApps.map(\.id) != apps.map(\.id) || newApps.map(\.isPlaying) != apps.map(\.isPlaying) { apps = newApps }

        for id in Set(taps.keys).union(volumes.keys) {
            if let app = grouped[id] {
                if let tap = taps[id], Set(tap.processes) != Set(app.processes) { taps[id] = nil } // process set changed
                apply(to: id, processes: app.processes)
            } else {
                taps[id] = nil // app quit
            }
        }
    }

    func shutdown() { taps.removeAll() }

    /// Example apps for demo renders. Doesn't create any audio taps.
    func showDemo() {
        outputName = "Speakers"
        mainVolume = 0.7
        apps = DemoData.audioApps.map(\.app)
        volumes = Dictionary(uniqueKeysWithValues: DemoData.audioApps.map { ($0.app.id, $0.volume) })
    }

    private func apply(to id: String, processes: [AudioObjectID]? = nil) {
        let gain = volume(for: id)
        if gain == 1 { taps[id] = nil; return }
        if let tap = taps[id] { tap.gain = gain; return }
        guard let processes = processes ?? apps.first(where: { $0.id == id })?.processes else { return }
        do {
            taps[id] = try AppTap(processes: processes, gain: gain, outputDevice: outputDevice)
            error = nil
        } catch {
            self.error = "\(error). Allow Pulse in System Settings → Privacy & Security → Screen & System Audio Recording."
        }
    }

    private func outputChanged() {
        outputDevice = CA.defaultOutput
        taps.removeAll()
        refresh()
    }
}

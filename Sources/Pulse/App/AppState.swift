import Foundation
import ServiceManagement

final class AppState: ObservableObject {
    @Published var cpu = 0.0
    @Published var gpu = 0.0
    @Published var ramUsed: UInt64 = 0
    @Published var ramTotal: UInt64 = 1
    @Published var netDown = 0.0
    @Published var netUp = 0.0
    @Published var diskFree: Int64 = 0
    @Published var diskTotal: Int64 = 1
    @Published var battery: BatteryInfo?

    /// The last minute of samples (one every 2 seconds), oldest first, for the trend lines.
    @Published private(set) var cpuHistory: [Double] = []
    @Published private(set) var gpuHistory: [Double] = []
    @Published private(set) var ramHistory: [Double] = []
    @Published private(set) var netHistory: [Double] = []
    private let historyLength = 30

    @Published private(set) var keepAwake = false
    @Published private(set) var lidSleepDisabled = false
    @Published private(set) var movieMode = MovieMode.isOn
    @Published private(set) var scrollInvert = false
    @Published var notice: String?

    @Published var keepAwakeWithLidClosed = UserDefaults.standard.object(forKey: "lidClosed") as? Bool ?? true {
        didSet { UserDefaults.standard.set(keepAwakeWithLidClosed, forKey: "lidClosed") }
    }

    let cleaning = CleaningMode()
    let mixer = VolumeMixer()

    private let cpuSampler = CPUSampler()
    private let netSampler = NetworkSampler()
    private let awake = AwakeAssertion(name: "Pulse Keep Awake",
                                       types: ["PreventUserIdleDisplaySleep", "PreventUserIdleSystemSleep"])
    private let movieAwake = AwakeAssertion(name: "Pulse Movie Mode", types: ["PreventUserIdleDisplaySleep"])
    private let scroll = MouseScrollInverter()

    var ramFraction: Double { Double(ramUsed) / Double(max(ramTotal, 1)) }

    func start() {
        lidSleepDisabled = LidSleep.isDisabled
        if movieMode { movieAwake.start() }
        if UserDefaults.standard.bool(forKey: "scrollInvert") { setScrollInvert(true) }
        if !UserDefaults.standard.bool(forKey: "didSetUpLogin") {
            UserDefaults.standard.set(true, forKey: "didSetUpLogin")
            try? SMAppService.mainApp.register()
        }
    }

    func refresh(detailed: Bool) {
        cpu = cpuSampler.sample()
        gpu = SystemStats.gpu()
        (ramUsed, ramTotal) = SystemStats.memory()
        (netDown, netUp) = netSampler.sample()
        append(cpu, to: &cpuHistory)
        append(gpu, to: &gpuHistory)
        append(ramFraction, to: &ramHistory)
        append(netDown + netUp, to: &netHistory)
        guard detailed else { return }
        (diskFree, diskTotal) = SystemStats.disk()
        battery = BatteryInfo.read()
        mixer.refresh()
    }

    private func append(_ value: Double, to history: inout [Double]) {
        history.append(value)
        if history.count > historyLength { history.removeFirst(history.count - historyLength) }
    }

    /// Fills the trend lines and turns Keep Awake on for demo renders, without touching the real power state.
    func showDemoHistory(cpu: [Double], gpu: [Double], memory: [Double]) {
        (cpuHistory, gpuHistory, ramHistory) = (cpu, gpu, memory)
        keepAwake = true
    }

    func shutdown() {
        if lidSleepDisabled { _ = LidSleep.setDisabled(false) }
        MovieMode.disable()
        mixer.shutdown()
        cleaning.stop()
    }

    // MARK: Keep Awake

    func setKeepAwake(_ on: Bool) {
        if on {
            awake.start()
            if keepAwakeWithLidClosed, !lidSleepDisabled {
                lidSleepDisabled = LidSleep.setDisabled(true)
                if !lidSleepDisabled { notice = "Lid-closed mode needs your password. Keeping awake with the lid open only." }
            }
        } else {
            awake.stop()
            if lidSleepDisabled { lidSleepDisabled = !LidSleep.setDisabled(false) }
        }
        keepAwake = awake.isOn
    }

    /// Lid sleep can stay disabled if Pulse quit while Keep Awake was on.
    var lidSleepStuck: Bool { lidSleepDisabled && !keepAwake }

    func restoreLidSleep() {
        if LidSleep.setDisabled(false) { lidSleepDisabled = false }
    }

    // MARK: Movie Mode

    func setMovieMode(_ on: Bool) {
        if on {
            MovieMode.enable()
            if MovieMode.isOn { movieAwake.start() } else { notice = "Allow Pulse to control System Events in System Settings → Privacy & Security → Automation." }
        } else {
            MovieMode.disable()
            movieAwake.stop()
        }
        movieMode = MovieMode.isOn
    }

    // MARK: Scroll & Cleaning

    func setScrollInvert(_ on: Bool) {
        if on {
            guard EventTap.hasAccessibility(prompt: true), scroll.start() else {
                notice = "Allow Pulse in System Settings → Privacy & Security → Accessibility, then try again."
                return
            }
        } else {
            scroll.stop()
        }
        scrollInvert = scroll.isOn
        UserDefaults.standard.set(scrollInvert, forKey: "scrollInvert")
    }

    func startCleaning() {
        guard EventTap.hasAccessibility(prompt: true), cleaning.start() else {
            notice = "Allow Pulse in System Settings → Privacy & Security → Accessibility, then try again."
            return
        }
    }

    // MARK: Login

    var launchAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            objectWillChange.send()
            if newValue { try? SMAppService.mainApp.register() } else { try? SMAppService.mainApp.unregister() }
        }
    }
}

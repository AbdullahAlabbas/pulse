import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private let popover = NSPopover()
    private let state = AppState()
    private let claude = ClaudeStore()
    private let settings = SettingsWindowController()
    private var timers: [Timer] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        let args = CommandLine.arguments
        // Images for the README: `Pulse --render-panel out.png [dark|light] [mac|claude] [--demo]` saves the panel, and
        // `Pulse --render-menubar out.png [dark|light] [--demo] [--values week,session,cpu,gpu,memory]` saves the menu
        // bar item; `--values` takes fractions from 0 to 1. `--demo` uses example values instead of this Mac's real usage.
        let demo = args.contains("--demo")
        if let i = args.firstIndex(of: "--render-panel"), i + 1 < args.count {
            let options = args.dropFirst(i + 2)
            renderPanel(to: args[i + 1], dark: !options.contains("light"), tab: options.contains("claude") ? .claude : .mac, demo: demo)
            return
        }
        if let i = args.firstIndex(of: "--render-menubar"), i + 1 < args.count {
            let values = args.firstIndex(of: "--values").flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil }?
                .split(separator: ",").compactMap { Double($0) }
            renderMenuBar(to: args[i + 1], dark: !args.dropFirst(i + 2).contains("light"), demo: demo || values != nil,
                          values: values?.count == 5 ? values : nil)
            return
        }
        // `Pulse --check-claude` reports whether the Claude Code login can be read, without printing it.
        if args.contains("--check-claude") {
            let (credentials, status) = ClaudeCredentials.loadReporting()
            let message = SecCopyErrorMessageString(status, nil) as String? ?? ""
            print("Keychain status: \(status) \(message)")
            print("Login found: \(credentials != nil), expired: \(credentials?.isExpired ?? false), plan: \(credentials?.plan ?? "-")")
            exit(0)
        }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.target = self
        statusItem.button?.action = #selector(togglePopover)

        let host = NSHostingController(rootView: panel())
        host.sizingOptions = .preferredContentSize
        popover.contentViewController = host
        popover.behavior = .transient

        state.start()
        claude.refresh()
        tick()
        schedule(every: 2) { [weak self] in self?.tick() }
        schedule(every: 300) { [weak self] in self?.claude.refresh(force: true) }
    }

    func applicationWillTerminate(_ notification: Notification) {
        state.shutdown()
    }

    private func panel() -> some View {
        PanelView { [weak self] in self?.openSettings() }
            .environmentObject(state)
            .environmentObject(claude)
    }

    private func openSettings() {
        popover.performClose(nil)
        settings.show(state: state)
    }

    private func schedule(every interval: TimeInterval, _ block: @escaping @MainActor () -> Void) {
        let timer = Timer(timeInterval: interval, repeats: true) { _ in MainActor.assumeIsolated { block() } }
        RunLoop.main.add(timer, forMode: .common)
        timers.append(timer)
    }

    private func tick() {
        state.refresh(detailed: popover.isShown)
        var content = MenuBarImage.Content()
        if ClaudeStore.isEnabled, MenuBarItems.isShown(MenuBarItems.claude) {
            content.claude = .init(weekLeft: claude.limits?.weekly?.left, sessionLeft: claude.limits?.session?.left)
        }
        if MenuBarItems.isShown(MenuBarItems.cpu) { content.meters.append(.init(label: "CPU", value: state.cpu, color: .cpu)) }
        if MenuBarItems.isShown(MenuBarItems.gpu) { content.meters.append(.init(label: "GPU", value: state.gpu, color: .gpu)) }
        if MenuBarItems.isShown(MenuBarItems.memory) { content.meters.append(.init(label: "RAM", value: state.ramFraction, color: .memory)) }
        statusItem.button?.image = MenuBarImage.make(content)
        statusItem.button?.toolTip = content.summary
        statusItem.button?.setAccessibilityLabel(content.summary)
    }

    @objc private func togglePopover() {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            state.refresh(detailed: true)
            claude.refresh()
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    /// Loads either example values or a few seconds of real samples, then runs `render`.
    private func prepareRender(demo: Bool, _ render: @escaping @MainActor () -> Void) {
        Task { @MainActor in
            if demo {
                state.showDemo()
                claude.showDemo()
            } else {
                state.start()
                claude.refresh()
                for _ in 0..<12 { // a few seconds of samples so the trend lines have data
                    state.refresh(detailed: true)
                    try? await Task.sleep(for: .milliseconds(500))
                }
                while claude.isRefreshing { try? await Task.sleep(for: .milliseconds(200)) }
            }
            render()
            exit(0)
        }
    }

    private func renderMenuBar(to path: String, dark: Bool, demo: Bool, values: [Double]? = nil) {
        prepareRender(demo: demo) { [self] in
            let v = values ?? [claude.limits?.weekly?.left ?? 0, claude.limits?.session?.left ?? 0, state.cpu, state.gpu, state.ramFraction]
            let content = MenuBarImage.Content(
                claude: .init(weekLeft: v[0], sessionLeft: v[1]),
                meters: [.init(label: "CPU", value: v[2], color: .cpu), .init(label: "GPU", value: v[3], color: .gpu),
                         .init(label: "RAM", value: v[4], color: .memory)])
            let image = MenuBarImage.make(content)
            let scale: CGFloat = 8
            let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(image.size.width * scale), pixelsHigh: Int(image.size.height * scale),
                                       bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                       colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            rep.size = image.size
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            NSAppearance(named: dark ? .darkAqua : .aqua)!.performAsCurrentDrawingAppearance {
                image.draw(in: NSRect(origin: .zero, size: image.size))
            }
            NSGraphicsContext.restoreGraphicsState()
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        }
    }

    private func renderPanel(to path: String, dark: Bool, tab: PanelTab, demo: Bool) {
        UserDefaults.standard.set(tab.rawValue, forKey: "panelTab")
        prepareRender(demo: demo) { [self] in
            let view = panel()
                .background(dark ? Color(white: 0.17) : Color(white: 0.96))
                .environment(\.colorScheme, dark ? .dark : .light)
                .environment(\.isStaticRender, true)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 3
            if let tiff = renderer.nsImage?.tiffRepresentation,
               let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                try? png.write(to: URL(fileURLWithPath: path))
            }
        }
    }
}

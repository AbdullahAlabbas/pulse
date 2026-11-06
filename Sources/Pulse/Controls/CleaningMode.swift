import AppKit
import SwiftUI

/// Blocks every keyboard, trackpad and mouse event. Exit by holding both ⌘ keys for 2 seconds,
/// or automatically after a timeout.
final class CleaningMode: ObservableObject {
    static let duration = 120
    private static let bothCommandKeys: UInt64 = 0x08 | 0x10 // NX_DEVICELCMDKEYMASK | NX_DEVICERCMDKEYMASK

    @Published private(set) var isOn = false
    @Published private(set) var secondsLeft = 0
    private var windows: [NSWindow] = []
    private var countdown: Timer?
    private var holdWork: DispatchWorkItem?
    private lazy var tap = EventTap(mask: CGEventMask.max) { [weak self] type, event in
        if type == .flagsChanged { self?.commandKeysChanged(event.flags.rawValue & Self.bothCommandKeys == Self.bothCommandKeys) }
        return nil
    }

    func start() -> Bool {
        guard !isOn, tap.start() else { return isOn }
        isOn = true
        secondsLeft = Self.duration
        windows = NSScreen.screens.map(makeOverlay)
        countdown = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            guard let self else { return }
            secondsLeft -= 1
            if secondsLeft <= 0 { stop() }
        }
        return true
    }

    func stop() {
        guard isOn else { return }
        tap.stop()
        countdown?.invalidate()
        holdWork?.cancel()
        windows.forEach { $0.orderOut(nil) }
        windows.removeAll()
        isOn = false
    }

    private func commandKeysChanged(_ bothDown: Bool) {
        holdWork?.cancel()
        guard bothDown else { return }
        let work = DispatchWorkItem { [weak self] in self?.stop() }
        holdWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: work)
    }

    private func makeOverlay(for screen: NSScreen) -> NSWindow {
        let window = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.level = .screenSaver
        window.backgroundColor = NSColor.black.withAlphaComponent(0.88)
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.contentView = NSHostingView(rootView: CleaningOverlay(mode: self))
        window.setFrame(screen.frame, display: true)
        window.orderFrontRegardless()
        return window
    }
}

private struct CleaningOverlay: View {
    @ObservedObject var mode: CleaningMode

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "sparkles").font(.system(size: 54))
            Text("Cleaning Mode").font(.system(size: 32, weight: .semibold))
            Text("Keyboard and trackpad are locked. Wipe away.").font(.title3).opacity(0.8)
            Text("Hold both ⌘ keys for 2 seconds to exit · ends in \(mode.secondsLeft)s")
                .font(.body.monospacedDigit()).opacity(0.6).padding(.top, 20)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

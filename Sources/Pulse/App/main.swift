import AppKit

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate() // NSApplication holds its delegate weakly; this local keeps it alive while run() blocks
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}

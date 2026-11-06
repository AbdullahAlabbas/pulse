import ApplicationServices

/// Wraps a CGEventTap. The handler returns the event to pass it on, or nil to swallow it.
final class EventTap {
    private var port: CFMachPort?
    private var source: CFRunLoopSource?
    private let mask: CGEventMask
    fileprivate let handler: (CGEventType, CGEvent) -> CGEvent?

    init(mask: CGEventMask, handler: @escaping (CGEventType, CGEvent) -> CGEvent?) {
        self.mask = mask
        self.handler = handler
    }

    var isRunning: Bool { port != nil }

    static func hasAccessibility(prompt: Bool) -> Bool {
        AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": prompt] as CFDictionary)
    }

    func start() -> Bool {
        guard port == nil else { return true }
        let callback: CGEventTapCallBack = { _, type, event, refcon in
            let tap = Unmanaged<EventTap>.fromOpaque(refcon!).takeUnretainedValue()
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                if let port = tap.port { CGEvent.tapEnable(tap: port, enable: true) }
                return Unmanaged.passUnretained(event)
            }
            guard let out = tap.handler(type, event) else { return nil }
            return Unmanaged.passUnretained(out)
        }
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                           eventsOfInterest: mask, callback: callback,
                                           userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return false }
        self.port = port
        source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        return true
    }

    func stop() {
        guard let port else { return }
        CGEvent.tapEnable(tap: port, enable: false)
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        CFMachPortInvalidate(port)
        self.port = nil
        source = nil
    }
}

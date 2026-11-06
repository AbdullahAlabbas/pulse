import CoreGraphics

/// Reverses scroll direction for wheel mice only. Trackpads and Magic Mouse send
/// continuous scroll events, so they're left alone.
final class MouseScrollInverter {
    private lazy var tap = EventTap(mask: CGEventMask(1) << CGEventType.scrollWheel.rawValue) { _, event in
        guard event.getIntegerValueField(.scrollWheelEventIsContinuous) == 0 else { return event }
        let fixed = event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1)
        let point = event.getIntegerValueField(.scrollWheelEventPointDeltaAxis1)
        let delta = event.getIntegerValueField(.scrollWheelEventDeltaAxis1)
        event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: -fixed)
        event.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: -point)
        event.setIntegerValueField(.scrollWheelEventDeltaAxis1, value: -delta)
        return event
    }

    var isOn: Bool { tap.isRunning }
    func start() -> Bool { tap.start() }
    func stop() { tap.stop() }
}

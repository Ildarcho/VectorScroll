import CoreGraphics

enum ScrollEvent {
    // The engine reports viewport movement. Quartz expects motion of the page.
    static func make(x: Int32, y: Int32) -> CGEvent? {
        guard x != 0 || y != 0 else { return nil }
        guard let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel,
                                  wheelCount: x == 0 ? 1 : 2,
                                  wheel1: -y, wheel2: -x, wheel3: 0) else { return nil }
        // Preserve the live cursor location supplied by Quartz. Assigning the
        // marker's position here can pull the pointer back on every frame.
        event.flags = []
        event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        return event
    }
}

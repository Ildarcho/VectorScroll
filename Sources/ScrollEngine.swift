import Foundation

struct ScrollSettings: Equatable {
    var speed: Double = 1
    var deadZone: Double = 10
    var exponent: Double = 1.65
    var horizontal: Bool = false
    var reverseX: Bool = false
    var reverseY: Bool = false
}

/// Displacements are in points relative to the anchor. Positive means right or down.
/// The caller converts the returned pixel steps to the target event convention.
struct ScrollEngine {
    private var xRemainder = 0.0
    private var yRemainder = 0.0

    init() {}

    mutating func reset() {
        xRemainder = 0
        yRemainder = 0
    }

    mutating func step(
        dx: Double, dy: Double, elapsed: Double, settings: ScrollSettings
    ) -> (x: Int32, y: Int32) {
        guard elapsed.isFinite, elapsed > 0,
              settings.speed.isFinite, settings.deadZone.isFinite, settings.exponent.isFinite else {
            reset()
            return (0, 0)
        }

        // Avoid replaying an entire backlog after a delayed frame.
        let seconds = min(elapsed, 1.0 / 30)
        let deadZone = min(max(settings.deadZone, 0), 40)
        let speed = min(max(settings.speed, 0.25), 3)
        let exponent = min(max(settings.exponent, 1), 2.5)

        func advance(_ offset: Double, reversed: Bool, remainder: inout Double) -> Int32 {
            guard offset.isFinite, abs(offset) > deadZone else {
                remainder = 0
                return 0
            }
            let distance = abs(offset) - deadZone
            let rate = min(4_000, 500 * speed * pow(distance / 100, exponent))
            let delta = (offset < 0) != reversed ? -rate * seconds : rate * seconds
            if remainder.sign != delta.sign { remainder = 0 }

            // Accumulate fractions so slow scrolling still moves at high refresh rates.
            let pixels = delta + remainder
            let step = Int32(pixels)
            remainder = pixels - Double(step)
            return step
        }

        let x = advance(settings.horizontal ? dx : 0, reversed: settings.reverseX, remainder: &xRemainder)
        let y = advance(dy, reversed: settings.reverseY, remainder: &yRemainder)
        return (x, y)
    }
}

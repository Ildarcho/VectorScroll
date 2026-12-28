import Foundation

@main
struct EngineTests {
    static func main() {
        checksDirectionsAndAxes()
        checksRateAcrossFrameIntervals()
        clearsFractionalMovement()
        boundsMovementAfterDelays()
        print("ScrollEngine: all checks passed")
    }

    static func checksDirectionsAndAxes() {
        var engine = ScrollEngine()
        var settings = ScrollSettings()
        func move(_ dx: Double, _ dy: Double) -> (Int32, Int32) {
            engine.step(dx: dx, dy: dy, elapsed: 0.02, settings: settings)
        }
        precondition(move(110, 110) == (0, 10))
        precondition(move(110, -110) == (0, -10))
        settings.horizontal = true
        precondition(move(-110, 110) == (-10, 10))
        settings.reverseY = true
        precondition(move(-110, 110) == (-10, -10))
        settings.reverseX = true
        precondition(move(-110, 110) == (10, -10))
        precondition(move(110, -10) == (-10, 0))
    }

    static func checksRateAcrossFrameIntervals() {
        func scrollForOneSecond(_ dy: Double, hz: Int, settings: ScrollSettings = .init()) -> Int {
            var engine = ScrollEngine()
            var total = 0
            for _ in 0..<hz {
                total += Int(engine.step(dx: 0, dy: dy, elapsed: 1 / Double(hz), settings: settings).y)
            }
            return total
        }
        for hz in [30, 60, 90, 120, 144, 240] {
            precondition(scrollForOneSecond(10, hz: hz) == 0)
            precondition(scrollForOneSecond(-9, hz: hz) == 0)
            precondition(abs(scrollForOneSecond(30, hz: hz) - 35) <= 1)
            precondition(abs(scrollForOneSecond(-110, hz: hz) + 500) <= 1)
            precondition(abs(scrollForOneSecond(1_000, hz: hz) - 4_000) <= 1)
        }
        let custom = ScrollSettings(speed: 2, deadZone: 20, exponent: 1)
        precondition(scrollForOneSecond(20, hz: 100, settings: custom) == 0)
        precondition(scrollForOneSecond(70, hz: 100, settings: custom) == 500)
    }

    static func clearsFractionalMovement() {
        var engine = ScrollEngine()
        var settings = ScrollSettings(horizontal: true)
        func move(_ dy: Double) -> (Int32, Int32) {
            // At 110 pt each call integrates 0.625 px.
            engine.step(dx: dy, dy: dy, elapsed: 0.00125, settings: settings)
        }
        precondition(move(110) == (0, 0))
        precondition(move(-110) == (0, 0))
        precondition(move(-110) == (-1, -1))
        engine.reset()
        precondition(move(110) == (0, 0))
        precondition(move(0) == (0, 0))
        precondition(move(110) == (0, 0))
        engine.reset()
        precondition(move(110) == (0, 0))
        settings.horizontal = false
        precondition(move(110) == (0, 1))
        settings.horizontal = true
        precondition(move(110) == (0, 0))
    }

    static func boundsMovementAfterDelays() {
        var engine = ScrollEngine()
        let motion = engine.step(dx: 0, dy: 10_000, elapsed: 5, settings: .init())
        precondition((0...134).contains(motion.y))
        for seconds in [Double.nan, .infinity, -1, 0] {
            precondition(engine.step(dx: 0, dy: 110, elapsed: seconds, settings: .init()).y == 0)
        }
        precondition(engine.step(dx: 0, dy: .nan, elapsed: 0.02, settings: .init()).y == 0)
    }
}

import CoreGraphics

// No event taps, global shortcuts, live input sampling, or event posting.
@main
struct InputTests {
    static func main() {
        interceptsOnlySelectedClicks()
        handlesSelectionChanges()
        detectsActivityChanges()
        buildsPixelScrollEvents()
        print("Input and scroll events: all checks passed")
    }

    static func interceptsOnlySelectedClicks() {
        var state = SideButton()
        func send(_ type: CGEventType, _ button: Int64) -> SideButton.Action {
            state.process(button: button, type: type, selection: 5)
        }
        precondition(send(.leftMouseDown, 0) == .pass)
        precondition(send(.rightMouseDown, 1) == .pass)
        precondition(send(.otherMouseUp, 4) == .pass)
        precondition(send(.otherMouseDragged, 4) == .pass)
        precondition(send(.otherMouseDown, 4) == .toggle)
        precondition(send(.otherMouseDown, 4) == .consume)
        precondition(send(.otherMouseDragged, 4) == .consume)
        for button: Int64 in [2, 3, 5] {
            precondition(send(.otherMouseDown, button) == .stopAndPass)
            precondition(send(.otherMouseDragged, button) == .pass)
            precondition(send(.otherMouseUp, button) == .pass)
        }
        precondition(send(.otherMouseUp, 4) == .consume)
        precondition(send(.otherMouseUp, 4) == .pass)
        precondition(send(.otherMouseDown, 4) == .toggle)
    }

    static func handlesSelectionChanges() {
        var state = SideButton()
        precondition(state.process(button: 4, type: .otherMouseDown, selection: 5) == .toggle)
        precondition(state.process(button: 4, type: .otherMouseUp, selection: 4) == .consume)
        precondition(state.process(button: 4, type: .otherMouseDown, selection: 4) == .stopAndPass)
        precondition(state.process(button: 3, type: .otherMouseDown, selection: 4) == .toggle)
        precondition(state.process(button: 3, type: .otherMouseUp, selection: 4) == .consume)
        precondition(state.process(button: 2, type: .otherMouseDown, selection: 3) == .toggle)
        precondition(state.process(button: 2, type: .otherMouseUp, selection: 3) == .consume)
        precondition(state.process(button: 4, type: .otherMouseDown, selection: 0) == .stopAndPass)
        // The user can change the selection before releasing the previous button.
        precondition(!state.hasHeldButtons)
        precondition(state.process(button: 4, type: .otherMouseDown, selection: 5) == .toggle)
        precondition(state.hasHeldButtons)
        precondition(state.process(button: 3, type: .otherMouseDown, selection: 4) == .toggle)
        precondition(state.process(button: 4, type: .otherMouseDragged, selection: 4) == .consume)
        precondition(state.process(button: 4, type: .otherMouseUp, selection: 4) == .consume)
        precondition(state.hasHeldButtons)
        precondition(state.process(button: 3, type: .otherMouseUp, selection: 4) == .consume)
        precondition(!state.hasHeldButtons)
        precondition(state.process(button: 4, type: .otherMouseUp, selection: 4) == .pass)
    }

    static func detectsActivityChanges() {
        let start = Activity(keys: 1, left: 2, right: 3, other: 4)
        precondition(start == Activity(keys: 1, left: 2, right: 3, other: 4))
        precondition(start != Activity(keys: 2, left: 2, right: 3, other: 4))
        precondition(start != Activity(keys: 1, left: 3, right: 3, other: 4))
        precondition(start != Activity(keys: 1, left: 2, right: 4, other: 4))
        precondition(start != Activity(keys: 1, left: 2, right: 3, other: 5))
    }

    static func buildsPixelScrollEvents() {
        let anchor = CGPoint(x: -230.5, y: 318.25) // a deliberately unrelated origin
        precondition(ScrollEvent.make(x: 0, y: 0) == nil)
        let deltas: [(Int32, Int32)] = [(0, 1), (-1, 0), (12, -23), (-92, 111)]
        for (x, y) in deltas {
            let before = CGEvent(source: nil)?.location
            guard let event = ScrollEvent.make(x: x, y: y) else {
                preconditionFailure("Missing nonzero scroll event")
            }
            precondition(event.type == .scrollWheel)
            let after = CGEvent(source: nil)?.location
            if before == after, let before, before != anchor {
                precondition(event.location != anchor, "The scroll event moves the cursor back to the marker")
                precondition(event.location == before, "Preserve the live Quartz location")
            }
            precondition(event.getIntegerValueField(.scrollWheelEventPointDeltaAxis1) == -Int64(y))
            precondition(event.getIntegerValueField(.scrollWheelEventPointDeltaAxis2) == -Int64(x))
            precondition(event.getIntegerValueField(.scrollWheelEventIsContinuous) == 1)
            precondition(event.flags.isEmpty)
        }
    }
}

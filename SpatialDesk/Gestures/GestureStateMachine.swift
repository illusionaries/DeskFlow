import CoreGraphics
import Foundation

struct HandProbabilities {
    let other: Float
    let openPalm: Float
    let raisedPalm: Float
    let fist: Float

    var usablePalm: Float { openPalm + raisedPalm }
}

enum GestureEvent {
    case enter
    case swipe(direction: Int)
    case select
}

struct HandObservation {
    let center: CGPoint
    let palmLength: CGFloat
    let probabilities: HandProbabilities?
    let timestamp: CFTimeInterval
}

struct GestureStateMachine {
    private var raisedSince: CFTimeInterval?
    private var loweredSince: CFTimeInterval?
    private var fistSince: CFTimeInterval?
    private var swipe = SwipeTracker()
    private var entryArmed = true
    private(set) var isSpatialActive = false

    mutating func setSpatialActive(_ active: Bool) {
        isSpatialActive = active
        reset()
        if active {
            entryArmed = false
        }
    }

    mutating func reset() {
        raisedSince = nil
        loweredSince = nil
        fistSince = nil
        swipe = SwipeTracker()
    }

    mutating func process(_ observation: HandObservation?) -> GestureEvent? {
        guard let observation else {
            reset()
            entryArmed = true
            return nil
        }
        let now = observation.timestamp
        if isSpatialActive {
            return processActiveGesture(observation)
        }

        guard let probabilities = observation.probabilities else { return nil }
        if probabilities.raisedPalm < 0.2 {
            if loweredSince == nil {
                loweredSince = now
            }
            if let loweredSince, now - loweredSince >= 0.3 {
                entryArmed = true
            }
        } else {
            loweredSince = nil
        }
        guard entryArmed else { return nil }
        guard probabilities.raisedPalm > 0.58, probabilities.usablePalm > 0.85 else {
            raisedSince = nil
            return nil
        }
        if raisedSince == nil {
            raisedSince = now
        }
        guard let raisedSince, now - raisedSince >= 0.38 else { return nil }
        self.raisedSince = nil
        entryArmed = false
        return .enter
    }

    private mutating func processActiveGesture(_ observation: HandObservation) -> GestureEvent? {
        let now = observation.timestamp
        if (observation.probabilities?.fist ?? 0) > 0.72 {
            swipe = SwipeTracker()
            if fistSince == nil {
                fistSince = now
            }
            guard let fistSince, now - fistSince >= 0.25 else { return nil }
            self.fistSince = nil
            return .select
        }
        fistSince = nil
        return swipe.process(observation)
    }
}

private struct SwipeTracker {
    private struct Position {
        let point: CGPoint
        let timestamp: CFTimeInterval
    }

    private let trackingGrace: CFTimeInterval = 0.16
    private var lastOpenPalm: CFTimeInterval?
    private var lastSampleTime: CFTimeInterval?
    private var positions: [Position] = []
    private var settlingFrom: Position?

    mutating func process(_ observation: HandObservation) -> GestureEvent? {
        let now = observation.timestamp
        if let lastSampleTime, now - lastSampleTime > trackingGrace {
            self = SwipeTracker()
        }
        if (observation.probabilities?.usablePalm ?? 0) > 0.72 {
            lastOpenPalm = now
        }
        guard let lastOpenPalm, now - lastOpenPalm <= trackingGrace else {
            self = SwipeTracker()
            return nil
        }
        lastSampleTime = now

        let current = Position(point: observation.center, timestamp: now)
        if let settlingFrom {
            // Require a pause between strokes so continuing motion or a quick return does not browse twice.
            if abs(current.point.x - settlingFrom.point.x) > 0.025 {
                self.settlingFrom = current
                return nil
            }
            guard now - settlingFrom.timestamp >= 0.14 else { return nil }
            self.settlingFrom = nil
        }

        positions.append(current)
        positions.removeAll { now - $0.timestamp > 0.32 }
        guard positions.count >= 3 else { return nil }

        let minimumDistance = min(0.11, max(0.065, observation.palmLength))
        // Start within the recent stroke, even when the hand was still just before moving.
        for start in positions.dropLast(2).reversed() {
            let duration = now - start.timestamp
            let dx = current.point.x - start.point.x
            let dy = current.point.y - start.point.y
            guard duration >= 0.075,
                  abs(dx) >= minimumDistance,
                  abs(dx) / duration >= 0.30,
                  abs(dx) > abs(dy) * 1.15 else { continue }

            positions.removeAll()
            settlingFrom = current
            return .swipe(direction: dx > 0 ? -1 : 1)
        }
        return nil
    }
}

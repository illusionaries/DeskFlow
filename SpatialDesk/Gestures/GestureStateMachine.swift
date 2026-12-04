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
    let probabilities: HandProbabilities
    let timestamp: CFTimeInterval
}

struct GestureStateMachine {
    private struct Position {
        let point: CGPoint
        let timestamp: CFTimeInterval
    }

    private var raisedSince: CFTimeInterval?
    private var loweredSince: CFTimeInterval?
    private var fistSince: CFTimeInterval?
    private var positions: [Position] = []
    private var lastSwipe = CFTimeInterval(0)
    private var lastSwipeDirection = 0
    private var activatedAt = CFTimeInterval(0)
    private var entryArmed = true
    private(set) var isSpatialActive = false

    mutating func setSpatialActive(_ active: Bool, timestamp: CFTimeInterval) {
        isSpatialActive = active
        raisedSince = nil
        loweredSince = nil
        fistSince = nil
        positions.removeAll()
        if active {
            activatedAt = timestamp
            entryArmed = false
        }
    }

    mutating func reset() {
        raisedSince = nil
        loweredSince = nil
        fistSince = nil
        positions.removeAll()
    }

    mutating func process(_ observation: HandObservation?) -> GestureEvent? {
        guard let observation else {
            raisedSince = nil
            loweredSince = nil
            fistSince = nil
            positions.removeAll()
            entryArmed = true
            return nil
        }
        let now = observation.timestamp
        let palmProbability = observation.probabilities.usablePalm

        if isSpatialActive {
            return processActiveGesture(observation, palmProbability: palmProbability, now: now)
        }

        positions.removeAll()
        if observation.probabilities.raisedPalm < 0.2 {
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
        guard observation.probabilities.raisedPalm > 0.58, palmProbability > 0.85 else {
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

    private mutating func processActiveGesture(
        _ observation: HandObservation,
        palmProbability: Float,
        now: CFTimeInterval
    ) -> GestureEvent? {
        if observation.probabilities.fist > 0.72 {
            positions.removeAll()
            if fistSince == nil {
                fistSince = now
            }
            guard let fistSince, now - fistSince >= 0.25 else { return nil }
            self.fistSince = nil
            return .select
        }
        fistSince = nil
        guard palmProbability > 0.72 else {
            positions.removeAll()
            return nil
        }
        positions.append(Position(point: observation.center, timestamp: now))
        positions.removeAll { now - $0.timestamp > 0.5 }
        guard now - activatedAt > 0.55, let first = positions.first else {
            return nil
        }
        let duration = now - first.timestamp
        guard duration >= 0.12 else { return nil }
        let dx = observation.center.x - first.point.x
        let dy = observation.center.y - first.point.y
        let velocity = dx / duration
        guard abs(dx) >= 0.14, abs(velocity) >= 0.55, abs(dx) > abs(dy) * 1.35 else {
            return nil
        }
        let direction = dx > 0 ? -1 : 1
        let cooldown = direction == lastSwipeDirection ? 0.65 : 0.22
        guard now - lastSwipe > cooldown else {
            positions.removeAll()
            return nil
        }
        lastSwipe = now
        lastSwipeDirection = direction
        positions.removeAll()
        return .swipe(direction: direction)
    }
}

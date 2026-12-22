import Foundation

public struct ScrollDetent: Sendable, Equatable {
    public enum Direction: Sendable, Equatable {
        case up
        case down
    }

    public let direction: Direction
    public let velocityGain: Float

    public init(direction: Direction, velocityGain: Float) {
        self.direction = direction
        self.velocityGain = velocityGain
    }
}

/// Converts raw continuous (trackpad / Magic Mouse) and discrete (notched wheel)
/// scroll events into well-paced mechanical encoder detent clicks.
public struct ScrollDetentTracker: Sendable {
    public var detentThreshold: Double
    public var continuousRefractory: TimeInterval
    public var discreteRefractory: TimeInterval
    public var idleResetInterval: TimeInterval

    private var accumulator: Double = 0.0
    private var lastDirection: ScrollDetent.Direction?
    private var lastEventTime: TimeInterval = -.infinity
    private var lastTriggerTime: TimeInterval = -.infinity

    public init(
        detentThreshold: Double = 30.0,
        continuousRefractory: TimeInterval = 0.022,
        discreteRefractory: TimeInterval = 0.018,
        idleResetInterval: TimeInterval = 0.15
    ) {
        self.detentThreshold = detentThreshold
        self.continuousRefractory = continuousRefractory
        self.discreteRefractory = discreteRefractory
        self.idleResetInterval = idleResetInterval
    }

    public mutating func reset() {
        accumulator = 0.0
        lastDirection = nil
        lastEventTime = -.infinity
        lastTriggerTime = -.infinity
    }

    public mutating func process(
        delta: Double,
        isContinuous: Bool,
        timestamp: TimeInterval,
        momentumPhase: Int64 = 0,
        scrollPhase: Int64 = 0
    ) -> ScrollDetent? {
        if delta == 0.0 || !delta.isFinite {
            return nil
        }

        if isContinuous {
            // Suppress momentum-end (3) and cancelled (8) rubber-band bounce phases.
            if momentumPhase == 3 || scrollPhase == 8 {
                accumulator = 0.0
                return nil
            }
            // Suppress tiny trailing inertia coast ticks after lifting fingers.
            if momentumPhase != 0 && abs(delta) < 1.5 {
                return nil
            }
        }

        let direction: ScrollDetent.Direction = delta > 0.0 ? .up : .down

        if !isContinuous {
            lastEventTime = timestamp
            lastDirection = direction
            accumulator = 0.0
            guard timestamp - lastTriggerTime >= discreteRefractory else {
                return nil
            }
            lastTriggerTime = timestamp
            let magnitude = abs(delta)
            let gain = Float(min(max(0.75 + magnitude * 0.06, 0.7), 1.05))
            return ScrollDetent(direction: direction, velocityGain: gain)
        }

        // Reset accumulator after idle gap or direction reversal.
        if timestamp - lastEventTime > idleResetInterval || (lastDirection != nil && lastDirection != direction) {
            accumulator = 0.0
        }

        lastEventTime = timestamp
        lastDirection = direction
        accumulator += abs(delta)

        guard accumulator >= detentThreshold else {
            return nil
        }

        // Keep remainder bounded so fast flicks don't stack up delayed clicks.
        accumulator = accumulator.truncatingRemainder(dividingBy: detentThreshold)

        guard timestamp - lastTriggerTime >= continuousRefractory else {
            return nil
        }

        lastTriggerTime = timestamp
        let normalized = abs(delta) / max(detentThreshold, 1.0)
        let gain = Float(min(max(0.72 + normalized * 0.28, 0.7), 1.05))
        return ScrollDetent(direction: direction, velocityGain: gain)
    }
}

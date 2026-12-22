import XCTest
@testable import KeynoteCore

final class ScrollDetentTrackerTests: XCTestCase {
    func testContinuousScrollRequiresThresholdAccumulation() {
        var tracker = ScrollDetentTracker(detentThreshold: 30.0, continuousRefractory: 0.02, idleResetInterval: 0.15)
        XCTAssertNil(tracker.process(delta: -12, isContinuous: true, timestamp: 1.00))
        XCTAssertNil(tracker.process(delta: -12, isContinuous: true, timestamp: 1.02))
        let fired = tracker.process(delta: -12, isContinuous: true, timestamp: 1.04)
        XCTAssertNotNil(fired)
        XCTAssertEqual(fired?.direction, .down)
    }

    func testContinuousScrollRespectsRefractoryInterval() {
        var tracker = ScrollDetentTracker(detentThreshold: 20.0, continuousRefractory: 0.05, idleResetInterval: 0.15)
        XCTAssertNotNil(tracker.process(delta: 25, isContinuous: true, timestamp: 1.00))
        XCTAssertNil(tracker.process(delta: 25, isContinuous: true, timestamp: 1.02))
        XCTAssertNotNil(tracker.process(delta: 25, isContinuous: true, timestamp: 1.06))
    }

    func testContinuousScrollResetsOnDirectionChange() {
        var tracker = ScrollDetentTracker(detentThreshold: 30.0, continuousRefractory: 0.01, idleResetInterval: 0.2)
        XCTAssertNil(tracker.process(delta: 25, isContinuous: true, timestamp: 1.00))
        // Direction reversal resets accumulated 25 points.
        XCTAssertNil(tracker.process(delta: -15, isContinuous: true, timestamp: 1.02))
        XCTAssertEqual(tracker.process(delta: -16, isContinuous: true, timestamp: 1.04)?.direction, .down)
    }

    func testDiscreteMouseWheelFiresPerNotch() {
        var tracker = ScrollDetentTracker(discreteRefractory: 0.015)
        XCTAssertEqual(tracker.process(delta: 1, isContinuous: false, timestamp: 2.00)?.direction, .up)
        XCTAssertNil(tracker.process(delta: 1, isContinuous: false, timestamp: 2.005))
        XCTAssertEqual(tracker.process(delta: -1, isContinuous: false, timestamp: 2.03)?.direction, .down)
    }

    func testContinuousMomentumEndAndCancelledBounceAreSuppressed() {
        var tracker = ScrollDetentTracker(detentThreshold: 20.0, continuousRefractory: 0.01, idleResetInterval: 0.2)
        // Momentum end (phase 3) must not fire
        XCTAssertNil(tracker.process(delta: -35, isContinuous: true, timestamp: 3.00, momentumPhase: 3, scrollPhase: 0))
        // Cancelled bounce (scrollPhase 8) must not fire
        XCTAssertNil(tracker.process(delta: -35, isContinuous: true, timestamp: 3.05, momentumPhase: 0, scrollPhase: 8))
        // Tiny trailing inertia delta during momentum (momentumPhase 2) must not fire
        XCTAssertNil(tracker.process(delta: -1.0, isContinuous: true, timestamp: 3.10, momentumPhase: 2, scrollPhase: 0))
    }
}

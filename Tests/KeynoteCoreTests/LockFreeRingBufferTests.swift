import XCTest
@testable import KeynoteCore

final class LockFreeRingBufferTests: XCTestCase {
    func testFIFOOrderAndEmptyPop() {
        let rb = LockFreeRingBuffer<Int>(capacity: 4)
        XCTAssertNil(rb.pop())
        XCTAssertTrue(rb.isEmpty)

        XCTAssertTrue(rb.push(1))
        XCTAssertTrue(rb.push(2))
        XCTAssertTrue(rb.push(3))
        XCTAssertTrue(rb.push(4))
        XCTAssertFalse(rb.push(5), "Buffer should report full at capacity")

        XCTAssertEqual(rb.pop(), 1)
        XCTAssertEqual(rb.pop(), 2)
        XCTAssertEqual(rb.pop(), 3)
        XCTAssertEqual(rb.pop(), 4)
        XCTAssertNil(rb.pop())
        XCTAssertTrue(rb.isEmpty)
    }

    func testWrapAroundAcrossMultipleCycles() {
        let rb = LockFreeRingBuffer<Int>(capacity: 8)
        for cycle in 0..<25 {
            let base = cycle * 100
            for i in 0..<6 {
                XCTAssertTrue(rb.push(base + i))
            }
            for i in 0..<6 {
                XCTAssertEqual(rb.pop(), base + i)
            }
            XCTAssertTrue(rb.isEmpty)
        }
    }
}

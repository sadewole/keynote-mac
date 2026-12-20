import XCTest
@testable import KeynoteCore

final class KeyboardLayoutMapTests: XCTestCase {
    func testSpatialPanOrdering() {
        XCTAssertLessThan(KeyboardLayoutMap.pan(forKeyCode: 53), -0.5)  // Esc
        XCTAssertLessThan(KeyboardLayoutMap.pan(forKeyCode: 0), -0.3)   // A
        XCTAssertLessThan(abs(KeyboardLayoutMap.pan(forKeyCode: 49)), 0.01) // Space
        XCTAssertGreaterThan(KeyboardLayoutMap.pan(forKeyCode: 36), 0.5) // Return
        XCTAssertGreaterThan(KeyboardLayoutMap.pan(forKeyCode: 124), 0.5) // Right Arrow
    }

    func testKeyCategories() {
        XCTAssertEqual(KeyboardLayoutMap.category(forKeyCode: 49), .spacebar)
        XCTAssertEqual(KeyboardLayoutMap.category(forKeyCode: 36), .enter)
        XCTAssertEqual(KeyboardLayoutMap.category(forKeyCode: 76), .enter)
        XCTAssertEqual(KeyboardLayoutMap.category(forKeyCode: 51), .backspace)
        XCTAssertEqual(KeyboardLayoutMap.category(forKeyCode: 117), .backspace)
        XCTAssertEqual(KeyboardLayoutMap.category(forKeyCode: 56), .modifier)
        XCTAssertEqual(KeyboardLayoutMap.category(forKeyCode: 0), .alpha)
    }

    func testModifierMasksExistForAllHardwareModifierKeyCodes() {
        for keyCode: UInt16 in 54...63 {
            XCTAssertNotNil(KeyboardLayoutMap.modifierMask(forKeyCode: keyCode), "Missing mask for modifier \(keyCode)")
        }
        XCTAssertNil(KeyboardLayoutMap.modifierMask(forKeyCode: 0))
    }
}

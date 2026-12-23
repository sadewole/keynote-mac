import XCTest
@testable import KeynoteCore

final class AccessibilityContextTests: XCTestCase {
    func testTextInputClassifierRecognizesTextRolesAndTerminals() {
        XCTAssertTrue(TextInputClassifier.isTextInput(role: "AXTextField", subrole: nil, isEditable: nil, bundleIdentifier: nil))
        XCTAssertTrue(TextInputClassifier.isTextInput(role: "AXTextArea", subrole: nil, isEditable: nil, bundleIdentifier: nil))
        XCTAssertTrue(TextInputClassifier.isTextInput(role: "AXComboBox", subrole: nil, isEditable: nil, bundleIdentifier: nil))
        XCTAssertTrue(TextInputClassifier.isTextInput(role: "AXTextField", subrole: "AXSearchField", isEditable: nil, bundleIdentifier: nil))
        XCTAssertTrue(TextInputClassifier.isTextInput(role: "AXWebArea", subrole: nil, isEditable: true, bundleIdentifier: "com.google.Chrome"))
        XCTAssertTrue(TextInputClassifier.isTextInput(role: "AXGroup", subrole: nil, isEditable: nil, isValueSettable: true, bundleIdentifier: "com.microsoft.VSCode"))
        XCTAssertTrue(TextInputClassifier.isTextInput(role: "AXGroup", subrole: nil, isEditable: nil, hasTextSelectionRange: true, bundleIdentifier: "com.tinyspeck.slackmacgap"))
        XCTAssertTrue(TextInputClassifier.isTextInput(role: "AXWindow", subrole: nil, isEditable: false, bundleIdentifier: "com.apple.Terminal"))
        XCTAssertTrue(TextInputClassifier.isTextInput(role: nil, subrole: nil, isEditable: nil, bundleIdentifier: "com.mitchellh.ghostty"))
    }

    func testTextInputClassifierRejectsNonTextElements() {
        XCTAssertFalse(TextInputClassifier.isTextInput(role: "AXWindow", subrole: nil, isEditable: false, bundleIdentifier: "com.apple.finder"))
        XCTAssertFalse(TextInputClassifier.isTextInput(role: "AXButton", subrole: nil, isEditable: nil, bundleIdentifier: "com.apple.Safari"))
        XCTAssertFalse(TextInputClassifier.isTextInput(role: "AXSlider", subrole: nil, isEditable: nil, isValueSettable: true, bundleIdentifier: "com.apple.systempreferences"))
        XCTAssertFalse(TextInputClassifier.isTextInput(role: "AXWebArea", subrole: nil, isEditable: false, bundleIdentifier: "com.apple.Safari"))
        XCTAssertFalse(TextInputClassifier.isTextInput(role: nil, subrole: nil, isEditable: nil, bundleIdentifier: "com.apple.finder"))
        // Opaque containers in Electron / third-party apps fail open so typing never falsely plays the non-text sound.
        XCTAssertTrue(TextInputClassifier.isTextInput(role: "AXWindow", subrole: nil, isEditable: nil, bundleIdentifier: "com.microsoft.VSCode"))
        XCTAssertTrue(TextInputClassifier.isTextInput(role: "AXGroup", subrole: nil, isEditable: nil, bundleIdentifier: "com.tinyspeck.slackmacgap"))
    }

    func testScrollBoundsAtEdgesAndMiddle() {
        let top = ScrollBounds.fromScrollBarValue(0.0)
        XCTAssertFalse(top.canScroll(direction: .up))
        XCTAssertTrue(top.canScroll(direction: .down))

        let bottom = ScrollBounds.fromScrollBarValue(1.0)
        XCTAssertTrue(bottom.canScroll(direction: .up))
        XCTAssertFalse(bottom.canScroll(direction: .down))

        let middle = ScrollBounds.fromScrollBarValue(0.5)
        XCTAssertTrue(middle.canScroll(direction: .up))
        XCTAssertTrue(middle.canScroll(direction: .down))

        XCTAssertTrue(ScrollBounds.unknown.canScroll(direction: .up))
        XCTAssertTrue(ScrollBounds.unknown.canScroll(direction: .down))
        XCTAssertFalse(ScrollBounds.none.canScroll(direction: .up))
        XCTAssertFalse(ScrollBounds.none.canScroll(direction: .down))
    }

    func testPrintableTypingKeyClassification() {
        XCTAssertTrue(KeyboardLayoutMap.isPrintableTypingKey(0))   // A
        XCTAssertTrue(KeyboardLayoutMap.isPrintableTypingKey(49))  // Space
        XCTAssertTrue(KeyboardLayoutMap.isPrintableTypingKey(51))  // Backspace
        XCTAssertFalse(KeyboardLayoutMap.isPrintableTypingKey(53)) // Escape
        XCTAssertFalse(KeyboardLayoutMap.isPrintableTypingKey(48)) // Tab
        XCTAssertFalse(KeyboardLayoutMap.isPrintableTypingKey(36)) // Return
        XCTAssertFalse(KeyboardLayoutMap.isPrintableTypingKey(55)) // Left Command
        XCTAssertFalse(KeyboardLayoutMap.isPrintableTypingKey(123)) // Left Arrow
    }

    func testNonScrollableChromeRoles() {
        XCTAssertTrue(TextInputClassifier.isNonScrollableChrome(role: "AXDesktop"))
        XCTAssertTrue(TextInputClassifier.isNonScrollableChrome(role: "AXMenuBar"))
        XCTAssertTrue(TextInputClassifier.isNonScrollableChrome(role: "AXDock"))
        XCTAssertFalse(TextInputClassifier.isNonScrollableChrome(role: "AXGroup"))
        XCTAssertFalse(TextInputClassifier.isNonScrollableChrome(role: "AXWindow"))
        XCTAssertFalse(TextInputClassifier.isNonScrollableChrome(role: "AXWebArea"))
    }
}

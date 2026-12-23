import XCTest
@testable import KeynoteCore

final class AppSettingsTests: XCTestCase {
    private func makeIsolatedDefaults() -> (UserDefaults, String) {
        let suiteName = "com.keynote.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        return (defaults, suiteName)
    }

    func testDefaultValuesMatchScreenshot() {
        let (defaults, suite) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let settings = AppSettings(userDefaults: defaults)
        XCTAssertTrue(settings.mouseClickEnabled)
        XCTAssertTrue(settings.mouseScrollEnabled)
        XCTAssertTrue(settings.keyPressEnabled)
        XCTAssertFalse(settings.spatialAudioEnabled)
        XCTAssertFalse(settings.randomizedPitchEnabled)
        XCTAssertEqual(settings.mouseSoundProfile, .razerOptical)
        XCTAssertEqual(settings.keyboardSoundProfile, .cherryMXRed)
        XCTAssertEqual(settings.volume, 0.25, accuracy: 0.001)
        XCTAssertTrue(settings.anySoundEnabled)
    }

    func testPersistenceAndVolumeClamping() {
        let (defaults, suite) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let first = AppSettings(userDefaults: defaults)
        first.mouseClickEnabled = false
        first.mouseScrollEnabled = false
        first.keyPressEnabled = false
        XCTAssertFalse(first.anySoundEnabled)

        first.spatialAudioEnabled = true
        first.randomizedPitchEnabled = true
        first.mouseSoundProfile = .kailhGM8
        first.keyboardSoundProfile = .ibmModelM
        first.volume = 1.8
        XCTAssertEqual(first.volume, 1.0)
        first.volume = -0.5
        XCTAssertEqual(first.volume, 0.0)
        first.volume = 0.42

        let second = AppSettings(userDefaults: defaults)
        XCTAssertFalse(second.mouseClickEnabled)
        XCTAssertFalse(second.mouseScrollEnabled)
        XCTAssertFalse(second.keyPressEnabled)
        XCTAssertTrue(second.spatialAudioEnabled)
        XCTAssertTrue(second.randomizedPitchEnabled)
        XCTAssertEqual(second.mouseSoundProfile, .kailhGM8)
        XCTAssertEqual(second.keyboardSoundProfile, .ibmModelM)
        XCTAssertEqual(second.volume, 0.42, accuracy: 0.001)
    }
}

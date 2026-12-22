import XCTest
@testable import KeynoteCore

final class SoundSynthesizerTests: XCTestCase {
    private func stats(of buffer: [Float]) -> (peak: Float, rms: Float, allFinite: Bool) {
        var peak: Float = 0
        var sumSq: Double = 0
        var allFinite = true
        for s in buffer {
            if !s.isFinite {
                allFinite = false
                continue
            }
            peak = max(peak, abs(s))
            sumSq += Double(s) * Double(s)
        }
        let rms = buffer.isEmpty ? 0 : Float(sqrt(sumSq / Double(buffer.count)))
        return (peak, rms, allFinite)
    }

    private func highFreqRatio(of buffer: [Float]) -> Float {
        guard buffer.count > 1 else { return 0 }
        var diffEnergy: Double = 0
        var totalEnergy: Double = 0
        for i in 1..<buffer.count {
            let d = Double(buffer[i] - buffer[i - 1])
            let s = Double(buffer[i])
            diffEnergy += d * d
            totalEnergy += s * s
        }
        return totalEnergy > 1e-12 ? Float(diffEnergy / totalEnergy) : 0
    }

    func testAllKeyboardProfilesAndCategoriesAreValid() {
        for profile in KeyboardSoundProfile.allCases {
            for category in KeyCategory.allCases {
                for isDown in [true, false] {
                    let buffer = SoundSynthesizer.synthesizeKey(
                        profile: profile,
                        category: category,
                        isDown: isDown,
                        variant: 0
                    )
                    XCTAssertFalse(buffer.isEmpty, "Empty buffer for \(profile) \(category) isDown=\(isDown)")
                    let s = stats(of: buffer)
                    XCTAssertTrue(s.allFinite, "Non-finite sample for \(profile) \(category)")
                    XCTAssertLessThanOrEqual(s.peak, 1.0, "Peak exceeded 1.0 for \(profile) \(category)")
                    XCTAssertGreaterThan(s.rms, 0.01, "RMS too quiet for \(profile) \(category)")
                }
            }
        }
    }

    func testAllMouseProfilesAndScrollTicksAreValid() {
        for profile in MouseSoundProfile.allCases {
            for isDown in [true, false] {
                let buffer = SoundSynthesizer.synthesizeMouseClick(profile: profile, isDown: isDown, variant: 0)
                XCTAssertFalse(buffer.isEmpty)
                let s = stats(of: buffer)
                XCTAssertTrue(s.allFinite)
                XCTAssertLessThanOrEqual(s.peak, 1.0)
                XCTAssertGreaterThan(s.rms, 0.01)
            }
        }

        for isUp in [true, false] {
            let buffer = SoundSynthesizer.synthesizeScrollTick(isUp: isUp, variant: 0)
            XCTAssertFalse(buffer.isEmpty)
            let s = stats(of: buffer)
            XCTAssertTrue(s.allFinite)
            XCTAssertLessThanOrEqual(s.peak, 1.0)
            XCTAssertGreaterThan(s.rms, 0.01)
        }
    }

    func testCherryMXBlueIsBrighterThanTopre() {
        let mxBlue = SoundSynthesizer.synthesizeKey(profile: .cherryMXBlue, category: .alpha, isDown: true, variant: 0)
        let topre = SoundSynthesizer.synthesizeKey(profile: .topreElectrostatic, category: .alpha, isDown: true, variant: 0)
        XCTAssertGreaterThan(highFreqRatio(of: mxBlue), highFreqRatio(of: topre))
    }

    func testNonTextFieldKeySoundIsDistinctAndBounded() {
        let down = SoundSynthesizer.synthesizeNonTextFieldKey(isDown: true, variant: 0)
        let up = SoundSynthesizer.synthesizeNonTextFieldKey(isDown: false, variant: 0)
        let regular = SoundSynthesizer.synthesizeKey(profile: .holyPanda, category: .alpha, isDown: true, variant: 0)

        let downStats = stats(of: down)
        let upStats = stats(of: up)
        XCTAssertTrue(downStats.allFinite && upStats.allFinite)
        XCTAssertLessThanOrEqual(downStats.peak, 0.7)
        XCTAssertGreaterThan(downStats.rms, 0.01)
        XCTAssertLessThan(upStats.peak, downStats.peak)
        XCTAssertLessThan(highFreqRatio(of: down), highFreqRatio(of: regular))
    }

    func testSoundBankGenerationPerformanceAndBounds() {
        let start = CFAbsoluteTimeGetCurrent()
        let bank = SoundBank()
        let elapsed = CFAbsoluteTimeGetCurrent() - start

        XCTAssertLessThan(elapsed, 1.5, "SoundBank generation took \(elapsed)s")
        XCTAssertGreaterThan(bank.soundCount, 0)
        XCTAssertFalse(bank.samples.isEmpty)

        let id = bank.keySoundID(profile: .holyPanda, category: .spacebar, isDown: true, variantIndex: 2)
        XCTAssertGreaterThanOrEqual(id, 0)
        XCTAssertLessThan(id, bank.soundCount)
        XCTAssertGreaterThan(bank.descriptors[id].count, 0)
    }
}

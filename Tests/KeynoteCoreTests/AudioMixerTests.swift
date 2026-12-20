import XCTest
@testable import KeynoteCore

final class AudioMixerTests: XCTestCase {
    private func renderStereo(_ mixer: AudioMixerState, frames: Int) -> (left: [Float], right: [Float]) {
        var left = [Float](repeating: 0, count: frames)
        var right = [Float](repeating: 0, count: frames)
        left.withUnsafeMutableBufferPointer { lPtr in
            right.withUnsafeMutableBufferPointer { rPtr in
                mixer.render(frameCount: frames, left: lPtr.baseAddress!, right: rPtr.baseAddress!)
            }
        }
        return (left, right)
    }

    private func energy(_ samples: [Float]) -> Double {
        samples.reduce(0.0) { $0 + Double($1) * Double($1) }
    }

    func testTriggerProducesAudioAndEqualPowerPanning() {
        let bank = SoundBank()
        let soundID = bank.keySoundID(profile: .holyPanda, category: .alpha, isDown: true, variantIndex: 0)

        let leftMixer = AudioMixerState(soundBank: bank, initialVolume: 0.8)
        leftMixer.enqueue(VoiceTrigger(soundID: soundID, gain: 1.0, pan: -1.0, pitchRate: 1.0))
        let leftOut = renderStereo(leftMixer, frames: 2048)
        XCTAssertGreaterThan(energy(leftOut.left), 1.0)
        XCTAssertLessThan(energy(leftOut.right), 1e-6)

        let rightMixer = AudioMixerState(soundBank: bank, initialVolume: 0.8)
        rightMixer.enqueue(VoiceTrigger(soundID: soundID, gain: 1.0, pan: 1.0, pitchRate: 1.0))
        let rightOut = renderStereo(rightMixer, frames: 2048)
        XCTAssertGreaterThan(energy(rightOut.right), 1.0)
        XCTAssertLessThan(energy(rightOut.left), 1e-6)

        let centerMixer = AudioMixerState(soundBank: bank, initialVolume: 0.8)
        centerMixer.enqueue(VoiceTrigger(soundID: soundID, gain: 1.0, pan: 0.0, pitchRate: 1.0))
        let centerOut = renderStereo(centerMixer, frames: 2048)
        XCTAssertEqual(energy(centerOut.left), energy(centerOut.right), accuracy: 1e-4)
    }

    func testMuteAndVolumeScaling() {
        let bank = SoundBank()
        let soundID = bank.keySoundID(profile: .cherryMXBlue, category: .alpha, isDown: true, variantIndex: 0)

        let mixer = AudioMixerState(soundBank: bank, initialVolume: 0.0)
        mixer.enqueue(VoiceTrigger(soundID: soundID, gain: 1.0, pan: 0.0, pitchRate: 1.0))
        let muted = renderStereo(mixer, frames: 1024)
        XCTAssertEqual(energy(muted.left), 0.0)
        XCTAssertEqual(energy(muted.right), 0.0)
    }

    func testPitchRateShortensPlayback() {
        let bank = SoundBank()
        let soundID = bank.keySoundID(profile: .gateronInkBlack, category: .alpha, isDown: true, variantIndex: 0)
        let total = bank.descriptors[soundID].count

        let fastMixer = AudioMixerState(soundBank: bank, initialVolume: 0.8)
        fastMixer.enqueue(VoiceTrigger(soundID: soundID, gain: 1.0, pan: 0.0, pitchRate: 2.0))
        let firstHalf = renderStereo(fastMixer, frames: total / 2 + 16)
        let afterEnd = renderStereo(fastMixer, frames: 256)

        XCTAssertGreaterThan(energy(firstHalf.left), 0.5)
        XCTAssertEqual(energy(afterEnd.left), 0.0, accuracy: 1e-6)
    }

    func testVoiceStealingAndSoftClippingStayBounded() {
        let bank = SoundBank()
        let soundID = bank.keySoundID(profile: .holyPanda, category: .spacebar, isDown: true, variantIndex: 0)
        let mixer = AudioMixerState(soundBank: bank, initialVolume: 1.0)

        for _ in 0..<48 {
            mixer.enqueue(VoiceTrigger(soundID: soundID, gain: 1.0, pan: 0.0, pitchRate: 1.0))
        }
        let out = renderStereo(mixer, frames: 1024)
        for sample in out.left {
            XCTAssertTrue(sample.isFinite)
            XCTAssertLessThanOrEqual(abs(sample), 1.0)
        }
        for sample in out.right {
            XCTAssertTrue(sample.isFinite)
            XCTAssertLessThanOrEqual(abs(sample), 1.0)
        }
    }
}

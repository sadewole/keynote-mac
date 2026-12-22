import AVFoundation
import Foundation
import os
import Synchronization

/// Real-time stereo mixer state with a fixed 32-voice pool and zero allocations inside `render`.
public final class AudioMixerState: @unchecked Sendable {
    public static let maxVoices = 32

    private struct Voice {
        var soundID: Int = 0
        var phase: Double = 0.0
        var pitchRate: Double = 1.0
        var leftGain: Float = 0.0
        var rightGain: Float = 0.0
        var age: UInt64 = 0
        var active: Bool = false
    }

    public let soundBank: SoundBank
    public let triggerQueue: LockFreeRingBuffer<VoiceTrigger>

    private let voices: UnsafeMutablePointer<Voice>
    private let descriptorsPtr: UnsafePointer<SoundDescriptor>
    private let samplesPtr: UnsafePointer<Float>
    private let descriptorCount: Int
    private let sampleCount: Int
    private let masterVolumeBits: Atomic<UInt32>
    private var voiceCounter: UInt64 = 0

    // Keep stable backing arrays alive via `soundBank` and copied UnsafeBuffer storage.
    private let descriptorsBuffer: UnsafeMutableBufferPointer<SoundDescriptor>
    private let samplesBuffer: UnsafeMutableBufferPointer<Float>

    public init(soundBank: SoundBank, initialVolume: Float = 0.75) {
        self.soundBank = soundBank
        self.triggerQueue = LockFreeRingBuffer(capacity: 128)
        self.voices = UnsafeMutablePointer<Voice>.allocate(capacity: Self.maxVoices)
        self.voices.initialize(repeating: Voice(), count: Self.maxVoices)

        self.descriptorsBuffer = .allocate(capacity: soundBank.descriptors.count)
        _ = self.descriptorsBuffer.initialize(from: soundBank.descriptors)
        self.descriptorsPtr = UnsafePointer(self.descriptorsBuffer.baseAddress!)
        self.descriptorCount = self.descriptorsBuffer.count

        self.samplesBuffer = .allocate(capacity: soundBank.samples.count)
        _ = self.samplesBuffer.initialize(from: soundBank.samples)
        self.samplesPtr = UnsafePointer(self.samplesBuffer.baseAddress!)
        self.sampleCount = self.samplesBuffer.count

        let clamped = SettingsSnapshot.clampVolume(initialVolume)
        self.masterVolumeBits = Atomic<UInt32>(clamped.bitPattern)
    }

    deinit {
        voices.deinitialize(count: Self.maxVoices)
        voices.deallocate()
        descriptorsBuffer.deinitialize()
        descriptorsBuffer.deallocate()
        samplesBuffer.deinitialize()
        samplesBuffer.deallocate()
    }

    public var masterVolume: Float {
        get { Float(bitPattern: masterVolumeBits.load(ordering: .relaxed)) }
        set {
            let clamped = SettingsSnapshot.clampVolume(newValue)
            masterVolumeBits.store(clamped.bitPattern, ordering: .relaxed)
        }
    }

    @discardableResult
    public func enqueue(_ trigger: VoiceTrigger) -> Bool {
        triggerQueue.push(trigger)
    }

    /// Pure real-time stereo render callback (safe to call from CoreAudio IO thread or unit tests).
    public func render(
        frameCount: Int,
        left: UnsafeMutablePointer<Float>,
        right: UnsafeMutablePointer<Float>
    ) {
        // Zero output buffers first.
        for i in 0..<frameCount {
            left[i] = 0.0
            right[i] = 0.0
        }

        // Drain pending triggers into the voice pool.
        while let trigger = triggerQueue.pop() {
            allocateVoice(for: trigger)
        }

        let volume = masterVolume
        if volume <= 0.0001 {
            // Still advance and expire voices cleanly so muted triggers don't burst later.
            for v in 0..<Self.maxVoices where voices[v].active {
                let desc = descriptorsPtr[voices[v].soundID]
                voices[v].phase += Double(frameCount) * voices[v].pitchRate
                if Int(voices[v].phase) >= desc.count - 1 {
                    voices[v].active = false
                }
            }
            return
        }

        // Mix active voices with linear fractional-sample interpolation.
        for v in 0..<Self.maxVoices {
            guard voices[v].active else { continue }
            let desc = descriptorsPtr[voices[v].soundID]
            let offset = desc.offset
            let count = desc.count
            let maxValidIndex = count - 1
            if maxValidIndex <= 0 || offset + count > sampleCount {
                voices[v].active = false
                continue
            }

            var phase = voices[v].phase
            let rate = voices[v].pitchRate
            let lg = voices[v].leftGain
            let rg = voices[v].rightGain

            for i in 0..<frameCount {
                let idx = Int(phase)
                if idx >= maxValidIndex {
                    voices[v].active = false
                    break
                }
                let frac = Float(phase - Double(idx))
                let s0 = samplesPtr[offset + idx]
                let s1 = samplesPtr[offset + idx + 1]
                let sample = s0 + (s1 - s0) * frac

                left[i] += sample * lg
                right[i] += sample * rg
                phase += rate
            }

            if voices[v].active {
                voices[v].phase = phase
                if Int(phase) >= maxValidIndex {
                    voices[v].active = false
                }
            }
        }

        // Apply master volume and gentle soft-clipper knee above 0.85.
        for i in 0..<frameCount {
            left[i] = softClip(left[i] * volume)
            right[i] = softClip(right[i] * volume)
        }
    }

    private func allocateVoice(for trigger: VoiceTrigger) {
        guard trigger.soundID >= 0 && trigger.soundID < descriptorCount else { return }
        let desc = descriptorsPtr[trigger.soundID]
        guard desc.count > 1 && desc.offset + desc.count <= sampleCount else { return }

        // Equal-power stereo panning law.
        let clampedPan = Double(min(max(trigger.pan, -1.0), 1.0))
        let angle = (clampedPan + 1.0) * (Double.pi * 0.25)
        let leftGain = Float(cos(angle)) * trigger.gain
        let rightGain = Float(sin(angle)) * trigger.gain

        // Find free slot, or steal the oldest active voice.
        var targetSlot = 0
        var oldestAge = UInt64.max
        for i in 0..<Self.maxVoices {
            if !voices[i].active {
                targetSlot = i
                break
            }
            if voices[i].age < oldestAge {
                oldestAge = voices[i].age
                targetSlot = i
            }
        }

        voiceCounter &+= 1
        voices[targetSlot] = Voice(
            soundID: trigger.soundID,
            phase: 0.0,
            pitchRate: Double(min(max(trigger.pitchRate, 0.5), 2.0)),
            leftGain: leftGain,
            rightGain: rightGain,
            age: voiceCounter,
            active: true
        )
    }

    @inline(__always)
    private func softClip(_ x: Float) -> Float {
        let knee: Float = 0.85
        let absX = abs(x)
        if absX <= knee {
            return x
        }
        let excess = (absX - knee) / (1.0 - knee)
        let compressed = knee + (1.0 - knee) * Float(tanh(Double(excess)))
        return x >= 0 ? compressed : -compressed
    }
}

/// Low-latency AVAudioEngine host powered by an `AVAudioSourceNode` pulling from `AudioMixerState`.
public final class AudioEngine: @unchecked Sendable {
    public let soundBank: SoundBank
    public let mixerState: AudioMixerState

    private let engine = AVAudioEngine()
    private var sourceNode: AVAudioSourceNode?
    private let stateLock = OSAllocatedUnfairLock<Bool>(initialState: false) // wantsRunning
    private let variantLock = OSAllocatedUnfairLock<Int>(initialState: 0)
    private var configObserver: NSObjectProtocol?

    public init(soundBank: SoundBank = SoundBank(), initialVolume: Float = 0.75) {
        self.soundBank = soundBank
        self.mixerState = AudioMixerState(soundBank: soundBank, initialVolume: initialVolume)

        let format = AVAudioFormat(standardFormatWithSampleRate: soundBank.sampleRate, channels: 2)!
        let mixer = self.mixerState

        let node = AVAudioSourceNode(format: format) { _, _, frameCount, audioBufferList -> OSStatus in
            let ablPointer = UnsafeMutableAudioBufferListPointer(audioBufferList)
            guard ablPointer.count >= 2,
                  let leftData = ablPointer[0].mData?.assumingMemoryBound(to: Float.self),
                  let rightData = ablPointer[1].mData?.assumingMemoryBound(to: Float.self) else {
                return noErr
            }
            mixer.render(frameCount: Int(frameCount), left: leftData, right: rightData)
            return noErr
        }

        self.sourceNode = node
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)

        self.configObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: engine,
            queue: nil
        ) { [weak self] _ in
            guard let self else { return }
            let shouldRun = self.stateLock.withLock { $0 }
            if shouldRun {
                self.startEngineIfNeeded()
            }
        }
    }

    deinit {
        if let observer = configObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        engine.stop()
    }

    public var isRunning: Bool {
        engine.isRunning
    }

    public func start() {
        stateLock.withLock { $0 = true }
        startEngineIfNeeded()
    }

    public func stop() {
        stateLock.withLock { $0 = false }
        if engine.isRunning {
            engine.stop()
        }
    }

    public func setVolume(_ volume: Float) {
        mixerState.masterVolume = volume
    }

    public func trigger(soundID: Int, gain: Float = 1.0, pan: Float = 0.0, pitchRate: Float = 1.0) {
        mixerState.enqueue(VoiceTrigger(soundID: soundID, gain: gain, pan: pan, pitchRate: pitchRate))
    }

    public func playKey(
        keyCode: UInt16,
        isDown: Bool,
        isTextInput: Bool = true,
        settings: SettingsSnapshot
    ) {
        let variant = nextVariantIndex(keySeed: Int(keyCode))
        let soundID: Int
        if isTextInput {
            let category = KeyboardLayoutMap.category(forKeyCode: keyCode)
            soundID = soundBank.keySoundID(
                profile: settings.keyboardSoundProfile,
                category: category,
                isDown: isDown,
                variantIndex: variant
            )
        } else {
            soundID = soundBank.nonTextFieldSoundID(isDown: isDown, variantIndex: variant)
        }
        let pan: Float = settings.spatialAudioEnabled ? KeyboardLayoutMap.pan(forKeyCode: keyCode) : 0.0
        let (pitchRate, gain) = variation(forRandomized: settings.randomizedPitchEnabled, keyCode: keyCode)
        trigger(soundID: soundID, gain: gain, pan: pan, pitchRate: pitchRate)
    }

    public func playMouseClick(
        isDown: Bool,
        pan: Float,
        settings: SettingsSnapshot
    ) {
        let variant = nextVariantIndex(keySeed: isDown ? 3 : 7)
        let soundID = soundBank.mouseSoundID(
            profile: settings.mouseSoundProfile,
            isDown: isDown,
            variantIndex: variant
        )
        let effectivePan: Float = settings.spatialAudioEnabled ? pan : 0.0
        let (pitchRate, gain) = variation(forRandomized: settings.randomizedPitchEnabled, keyCode: nil)
        trigger(soundID: soundID, gain: gain, pan: effectivePan, pitchRate: pitchRate)
    }

    public func playMouseScroll(
        detent: ScrollDetent,
        pan: Float,
        settings: SettingsSnapshot
    ) {
        let variant = nextVariantIndex(keySeed: detent.direction == .up ? 11 : 13)
        let soundID = soundBank.scrollSoundID(isUp: detent.direction == .up, variantIndex: variant)
        let effectivePan: Float = settings.spatialAudioEnabled ? pan : 0.0
        let (pitchRate, jitterGain) = variation(forRandomized: settings.randomizedPitchEnabled, keyCode: nil)
        trigger(soundID: soundID, gain: detent.velocityGain * jitterGain, pan: effectivePan, pitchRate: pitchRate)
    }

    /// Plays a brief 3-key + spacebar + mouse-click sequence to preview active profile, volume, spatial pan, and pitch.
    public func playPreviewSequence(settings: SettingsSnapshot) {
        start()
        let keySteps: [(delay: TimeInterval, keyCode: UInt16)] = [
            (0.00, 0),  // A (left)
            (0.11, 5),  // G (center)
            (0.22, 37), // L (right)
            (0.35, 49)  // Spacebar
        ]
        for step in keySteps {
            DispatchQueue.global(qos: .userInteractive).asyncAfter(deadline: .now() + step.delay) { [weak self] in
                self?.playKey(keyCode: step.keyCode, isDown: true, settings: settings)
            }
            DispatchQueue.global(qos: .userInteractive).asyncAfter(deadline: .now() + step.delay + 0.06) { [weak self] in
                self?.playKey(keyCode: step.keyCode, isDown: false, settings: settings)
            }
        }
        DispatchQueue.global(qos: .userInteractive).asyncAfter(deadline: .now() + 0.50) { [weak self] in
            self?.playMouseClick(isDown: true, pan: 0.25, settings: settings)
        }
        DispatchQueue.global(qos: .userInteractive).asyncAfter(deadline: .now() + 0.56) { [weak self] in
            self?.playMouseClick(isDown: false, pan: 0.25, settings: settings)
        }
    }

    private func startEngineIfNeeded() {
        guard !engine.isRunning else { return }
        engine.prepare()
        try? engine.start()
    }

    private func nextVariantIndex(keySeed: Int) -> Int {
        variantLock.withLock { value in
            value = (value &+ 1) & 0x7FFF
            return value &+ keySeed
        }
    }

    private func variation(forRandomized randomized: Bool, keyCode: UInt16?) -> (pitchRate: Float, gain: Float) {
        if randomized {
            let pitch = Float.random(in: 0.945...1.055)
            let gain = Float.random(in: 0.92...1.08)
            return (pitch, gain)
        }
        if let keyCode {
            // Tiny deterministic per-key variance makes the keyboard feel physically alive even without randomization.
            let offset = Float((Int(keyCode) % 7) - 3) * 0.004
            return (1.0 + offset, 1.0)
        }
        return (1.0, 1.0)
    }
}

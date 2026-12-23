import Foundation

/// Deterministic SplitMix64 PRNG for reproducible, zero-allocation synthesis.
public struct SplitMix64: Sendable {
    private var state: UInt64

    public init(seed: UInt64) {
        self.state = seed == 0 ? 0x9E37_79B9_7F4A_7C15 : seed
    }

    public mutating func nextUInt64() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    public mutating func nextUnit() -> Double {
        Double(nextUInt64() >> 11) * (1.0 / 9_007_199_254_740_992.0)
    }

    public mutating func nextSignedFloat() -> Float {
        Float(nextUnit() * 2.0 - 1.0)
    }

    public mutating func nextDouble(in range: ClosedRange<Double>) -> Double {
        range.lowerBound + (range.upperBound - range.lowerBound) * nextUnit()
    }
}

/// Robert Bristow-Johnson (RBJ) 2nd-order biquad filter.
public struct BiquadFilter: Sendable {
    public enum Mode: Sendable {
        case lowpass
        case highpass
        case bandpass
        case peaking(gainDB: Double)
    }

    private let b0: Double
    private let b1: Double
    private let b2: Double
    private let a1: Double
    private let a2: Double
    private var z1: Double = 0.0
    private var z2: Double = 0.0

    public init(mode: Mode, frequency: Double, q: Double, sampleRate: Double) {
        let clampedFreq = min(max(frequency, 20.0), sampleRate * 0.48)
        let clampedQ = max(q, 0.1)
        let w0 = 2.0 * Double.pi * clampedFreq / sampleRate
        let cosW0 = cos(w0)
        let sinW0 = sin(w0)
        let alpha = sinW0 / (2.0 * clampedQ)

        let rawB0, rawB1, rawB2, rawA0, rawA1, rawA2: Double

        switch mode {
        case .lowpass:
            rawB0 = (1.0 - cosW0) * 0.5
            rawB1 = 1.0 - cosW0
            rawB2 = (1.0 - cosW0) * 0.5
            rawA0 = 1.0 + alpha
            rawA1 = -2.0 * cosW0
            rawA2 = 1.0 - alpha
        case .highpass:
            rawB0 = (1.0 + cosW0) * 0.5
            rawB1 = -(1.0 + cosW0)
            rawB2 = (1.0 + cosW0) * 0.5
            rawA0 = 1.0 + alpha
            rawA1 = -2.0 * cosW0
            rawA2 = 1.0 - alpha
        case .bandpass:
            rawB0 = alpha
            rawB1 = 0.0
            rawB2 = -alpha
            rawA0 = 1.0 + alpha
            rawA1 = -2.0 * cosW0
            rawA2 = 1.0 - alpha
        case .peaking(let gainDB):
            let a = pow(10.0, gainDB / 40.0)
            rawB0 = 1.0 + alpha * a
            rawB1 = -2.0 * cosW0
            rawB2 = 1.0 - alpha * a
            rawA0 = 1.0 + alpha / a
            rawA1 = -2.0 * cosW0
            rawA2 = 1.0 - alpha / a
        }

        let invA0 = 1.0 / rawA0
        self.b0 = rawB0 * invA0
        self.b1 = rawB1 * invA0
        self.b2 = rawB2 * invA0
        self.a1 = rawA1 * invA0
        self.a2 = rawA2 * invA0
    }

    public mutating func process(_ x: Float) -> Float {
        let xd = Double(x)
        let y = b0 * xd + z1
        z1 = b1 * xd - a1 * y + z2
        z2 = b2 * xd - a2 * y
        return Float(y)
    }

    public mutating func processInPlace(_ buffer: inout [Float]) {
        for i in buffer.indices {
            buffer[i] = process(buffer[i])
        }
    }
}

/// Multi-stage physical-modeling acoustic synthesizer for mechanical switches,
/// PBT/ABS keycap modal resonances, desk reflections, mouse microswitches, and scroll encoders.
public enum SoundSynthesizer {
    public static let sampleRate: Double = 48_000.0

    private struct SwitchRecipe {
        let durationMs: Double
        // Stage 1: Early tactile bump / click-jacket / click-bar
        let preClickFreq: Double
        let preClickQ: Double
        let preClickDecayMs: Double
        let preClickGain: Float
        let bottomOutDelayMs: Double

        // Stage 2: Keycap hollow modal resonances (gives "marbly" / "creamy" / "clacky" character)
        let mode1Freq: Double
        let mode1DecayMs: Double
        let mode1Gain: Float
        let mode2Freq: Double
        let mode2DecayMs: Double
        let mode2Gain: Float
        let mode3Freq: Double
        let mode3DecayMs: Double
        let mode3Gain: Float

        // Stage 3: Stem plastic impact & case/plate thock
        let stemFreq: Double
        let stemQ: Double
        let stemDecayMs: Double
        let stemGain: Float
        let bodyFreq: Double
        let bodyDecayMs: Double
        let bodyGain: Float

        // Optional metallic spring ping (Model M / Typewriter)
        let springFreq: Double
        let springDecayMs: Double
        let springGain: Float

        // Overall tonal shaping & warmth
        let lowpassFreq: Double
        let highpassFreq: Double
        let presenceFreq: Double
        let presenceGainDB: Double
        let warmthDrive: Float
        let deskReflectionGain: Float
    }

    private struct MouseRecipe {
        let durationMs: Double
        let leafFreq: Double
        let leafQ: Double
        let leafDecayMs: Double
        let leafGain: Float
        let leafToneFreq: Double
        let leafToneGain: Float
        let bounceDelayMs: Double
        let bounceGain: Float
        let shellFreq: Double
        let shellQ: Double
        let shellDecayMs: Double
        let shellGain: Float
        let bodyFreq: Double
        let bodyDecayMs: Double
        let bodyGain: Float
        let lowpassFreq: Double
        let highpassFreq: Double
    }

    private static func recipe(for profile: KeyboardSoundProfile) -> SwitchRecipe {
        switch profile {
        case .cherryMXRed:
            // Classic dry, snappy ABS-keycap mechanical "clack" — tight, bright, minimal sub-bass boom
            return SwitchRecipe(
                durationMs: 28,
                preClickFreq: 3200, preClickQ: 2.0, preClickDecayMs: 1.0, preClickGain: 0.0, bottomOutDelayMs: 0.0,
                mode1Freq: 960, mode1DecayMs: 4.0, mode1Gain: 0.28,
                mode2Freq: 2150, mode2DecayMs: 3.2, mode2Gain: 0.56,
                mode3Freq: 4100, mode3DecayMs: 2.0, mode3Gain: 0.44,
                stemFreq: 2650, stemQ: 1.9, stemDecayMs: 3.2, stemGain: 0.82,
                bodyFreq: 255, bodyDecayMs: 6.5, bodyGain: 0.30,
                springFreq: 0, springDecayMs: 1, springGain: 0,
                lowpassFreq: 8400, highpassFreq: 135, presenceFreq: 2700, presenceGainDB: 4.5,
                warmthDrive: 1.15, deskReflectionGain: 0.06
            )
        case .creamyPEFoam:
            // Unmistakable hollow "marbly / poppy" custom PE-foam board with prominent pitched cavity pop
            return SwitchRecipe(
                durationMs: 44,
                preClickFreq: 1950, preClickQ: 3.2, preClickDecayMs: 1.4, preClickGain: 0.10, bottomOutDelayMs: 0.4,
                mode1Freq: 690, mode1DecayMs: 9.2, mode1Gain: 0.96,
                mode2Freq: 1390, mode2DecayMs: 6.8, mode2Gain: 0.78,
                mode3Freq: 2420, mode3DecayMs: 3.2, mode3Gain: 0.22,
                stemFreq: 1180, stemQ: 2.6, stemDecayMs: 4.0, stemGain: 0.30,
                bodyFreq: 165, bodyDecayMs: 12.0, bodyGain: 0.70,
                springFreq: 0, springDecayMs: 1, springGain: 0,
                lowpassFreq: 3300, highpassFreq: 75, presenceFreq: 1050, presenceGainDB: 6.5,
                warmthDrive: 1.60, deskReflectionGain: 0.20
            )
        case .bobaU4T:
            // Distinct two-stage tactile bump (+2.3ms) into heavy, thick PBT deep thock
            return SwitchRecipe(
                durationMs: 52,
                preClickFreq: 2350, preClickQ: 3.6, preClickDecayMs: 1.8, preClickGain: 0.56, bottomOutDelayMs: 2.3,
                mode1Freq: 410, mode1DecayMs: 11.0, mode1Gain: 0.72,
                mode2Freq: 880, mode2DecayMs: 6.5, mode2Gain: 0.44,
                mode3Freq: 1650, mode3DecayMs: 3.2, mode3Gain: 0.20,
                stemFreq: 920, stemQ: 2.0, stemDecayMs: 5.4, stemGain: 0.48,
                bodyFreq: 128, bodyDecayMs: 16.0, bodyGain: 1.05,
                springFreq: 0, springDecayMs: 1, springGain: 0,
                lowpassFreq: 2900, highpassFreq: 55, presenceFreq: 520, presenceGainDB: 4.5,
                warmthDrive: 1.75, deskReflectionGain: 0.22
            )
        case .holyPanda:
            // Lively, bright, snappy polycarbonate-plate clack with energetic tactile snap
            return SwitchRecipe(
                durationMs: 38,
                preClickFreq: 3400, preClickQ: 3.8, preClickDecayMs: 1.5, preClickGain: 0.42, bottomOutDelayMs: 1.3,
                mode1Freq: 820, mode1DecayMs: 5.8, mode1Gain: 0.48,
                mode2Freq: 1920, mode2DecayMs: 4.6, mode2Gain: 0.68,
                mode3Freq: 3550, mode3DecayMs: 2.8, mode3Gain: 0.46,
                stemFreq: 1750, stemQ: 2.4, stemDecayMs: 4.0, stemGain: 0.62,
                bodyFreq: 205, bodyDecayMs: 9.0, bodyGain: 0.58,
                springFreq: 0, springDecayMs: 1, springGain: 0,
                lowpassFreq: 6800, highpassFreq: 95, presenceFreq: 1950, presenceGainDB: 5.0,
                warmthDrive: 1.35, deskReflectionGain: 0.14
            )
        case .gateronInkBlack:
            // Dark, muted, heavy lubed linear bass thump — almost zero high-frequency clack
            return SwitchRecipe(
                durationMs: 48,
                preClickFreq: 1400, preClickQ: 1.5, preClickDecayMs: 1.0, preClickGain: 0.0, bottomOutDelayMs: 0.0,
                mode1Freq: 310, mode1DecayMs: 10.5, mode1Gain: 0.66,
                mode2Freq: 640, mode2DecayMs: 5.8, mode2Gain: 0.32,
                mode3Freq: 1180, mode3DecayMs: 2.8, mode3Gain: 0.12,
                stemFreq: 580, stemQ: 1.6, stemDecayMs: 6.2, stemGain: 0.36,
                bodyFreq: 118, bodyDecayMs: 16.5, bodyGain: 1.10,
                springFreq: 0, springDecayMs: 1, springGain: 0,
                lowpassFreq: 1850, highpassFreq: 50, presenceFreq: 320, presenceGainDB: 5.0,
                warmthDrive: 1.85, deskReflectionGain: 0.16
            )
        case .cherryMXBlue:
            // Razor-sharp high-pitched click-jacket snap separated by 3.2ms from crisp bottom-out
            return SwitchRecipe(
                durationMs: 42,
                preClickFreq: 6350, preClickQ: 6.8, preClickDecayMs: 1.4, preClickGain: 1.15, bottomOutDelayMs: 3.2,
                mode1Freq: 860, mode1DecayMs: 5.0, mode1Gain: 0.28,
                mode2Freq: 2250, mode2DecayMs: 3.6, mode2Gain: 0.40,
                mode3Freq: 4650, mode3DecayMs: 2.2, mode3Gain: 0.48,
                stemFreq: 2050, stemQ: 2.6, stemDecayMs: 3.4, stemGain: 0.46,
                bodyFreq: 245, bodyDecayMs: 7.5, bodyGain: 0.38,
                springFreq: 0, springDecayMs: 1, springGain: 0,
                lowpassFreq: 12500, highpassFreq: 140, presenceFreq: 6000, presenceGainDB: 6.5,
                warmthDrive: 1.15, deskReflectionGain: 0.10
            )
        case .kailhBoxJade:
            // Chunky, lower-pitched metallic click-bar snap + beefy bottom-out
            return SwitchRecipe(
                durationMs: 48,
                preClickFreq: 4050, preClickQ: 6.4, preClickDecayMs: 2.1, preClickGain: 1.20, bottomOutDelayMs: 2.1,
                mode1Freq: 580, mode1DecayMs: 8.0, mode1Gain: 0.56,
                mode2Freq: 1480, mode2DecayMs: 5.2, mode2Gain: 0.54,
                mode3Freq: 3650, mode3DecayMs: 3.0, mode3Gain: 0.58,
                stemFreq: 1380, stemQ: 2.8, stemDecayMs: 4.8, stemGain: 0.58,
                bodyFreq: 175, bodyDecayMs: 12.5, bodyGain: 0.78,
                springFreq: 3150, springDecayMs: 11.0, springGain: 0.16,
                lowpassFreq: 10800, highpassFreq: 85, presenceFreq: 3800, presenceGainDB: 6.0,
                warmthDrive: 1.55, deskReflectionGain: 0.18
            )
        case .topreElectrostatic:
            // Soft, cushioned, velvety rubber-dome "thock-thock" — zero sharp plastic clack
            return SwitchRecipe(
                durationMs: 56,
                preClickFreq: 1100, preClickQ: 1.4, preClickDecayMs: 2.6, preClickGain: 0.12, bottomOutDelayMs: 0.8,
                mode1Freq: 270, mode1DecayMs: 14.0, mode1Gain: 0.82,
                mode2Freq: 520, mode2DecayMs: 8.0, mode2Gain: 0.34,
                mode3Freq: 950, mode3DecayMs: 3.2, mode3Gain: 0.10,
                stemFreq: 460, stemQ: 1.3, stemDecayMs: 7.5, stemGain: 0.38,
                bodyFreq: 112, bodyDecayMs: 18.0, bodyGain: 1.05,
                springFreq: 0, springDecayMs: 1, springGain: 0,
                lowpassFreq: 1450, highpassFreq: 45, presenceFreq: 340, presenceGainDB: 5.0,
                warmthDrive: 1.80, deskReflectionGain: 0.18
            )
        case .cherryMXBrown:
            // Light, crisp, understated everyday office tactile
            return SwitchRecipe(
                durationMs: 32,
                preClickFreq: 3350, preClickQ: 2.8, preClickDecayMs: 1.3, preClickGain: 0.24, bottomOutDelayMs: 1.1,
                mode1Freq: 680, mode1DecayMs: 5.2, mode1Gain: 0.36,
                mode2Freq: 1580, mode2DecayMs: 3.8, mode2Gain: 0.42,
                mode3Freq: 2950, mode3DecayMs: 2.2, mode3Gain: 0.30,
                stemFreq: 1550, stemQ: 2.0, stemDecayMs: 3.6, stemGain: 0.52,
                bodyFreq: 225, bodyDecayMs: 7.5, bodyGain: 0.42,
                springFreq: 0, springDecayMs: 1, springGain: 0,
                lowpassFreq: 6000, highpassFreq: 110, presenceFreq: 2100, presenceGainDB: 2.5,
                warmthDrive: 1.20, deskReflectionGain: 0.10
            )
        case .ibmModelM:
            // Heavy buckling-spring snap + unmistakable long metallic spring twang
            return SwitchRecipe(
                durationMs: 82,
                preClickFreq: 4650, preClickQ: 5.8, preClickDecayMs: 2.2, preClickGain: 0.96, bottomOutDelayMs: 2.5,
                mode1Freq: 740, mode1DecayMs: 8.5, mode1Gain: 0.48,
                mode2Freq: 1820, mode2DecayMs: 5.6, mode2Gain: 0.56,
                mode3Freq: 3650, mode3DecayMs: 3.4, mode3Gain: 0.52,
                stemFreq: 1680, stemQ: 2.8, stemDecayMs: 5.0, stemGain: 0.58,
                bodyFreq: 210, bodyDecayMs: 13.0, bodyGain: 0.64,
                springFreq: 2480, springDecayMs: 38.0, springGain: 0.34,
                lowpassFreq: 10400, highpassFreq: 105, presenceFreq: 3400, presenceGainDB: 4.5,
                warmthDrive: 1.40, deskReflectionGain: 0.18
            )
        case .vintageTypewriter:
            // Steel striker bar snap + mechanical body + brass carriage bell on Return
            return SwitchRecipe(
                durationMs: 84,
                preClickFreq: 6400, preClickQ: 5.6, preClickDecayMs: 2.6, preClickGain: 1.00, bottomOutDelayMs: 1.8,
                mode1Freq: 880, mode1DecayMs: 8.0, mode1Gain: 0.46,
                mode2Freq: 2250, mode2DecayMs: 5.8, mode2Gain: 0.60,
                mode3Freq: 4750, mode3DecayMs: 3.8, mode3Gain: 0.60,
                stemFreq: 1980, stemQ: 3.6, stemDecayMs: 5.8, stemGain: 0.66,
                bodyFreq: 270, bodyDecayMs: 14.0, bodyGain: 0.56,
                springFreq: 1860, springDecayMs: 30.0, springGain: 0.28,
                lowpassFreq: 12800, highpassFreq: 135, presenceFreq: 4400, presenceGainDB: 5.5,
                warmthDrive: 1.45, deskReflectionGain: 0.18
            )
        case .macBookScissor:
            // Ultra-short (16ms), dry, flat laptop scissor tap
            return SwitchRecipe(
                durationMs: 16,
                preClickFreq: 4500, preClickQ: 4.0, preClickDecayMs: 0.9, preClickGain: 0.50, bottomOutDelayMs: 0.4,
                mode1Freq: 1120, mode1DecayMs: 2.4, mode1Gain: 0.30,
                mode2Freq: 2650, mode2DecayMs: 1.8, mode2Gain: 0.46,
                mode3Freq: 5100, mode3DecayMs: 1.2, mode3Gain: 0.34,
                stemFreq: 2450, stemQ: 2.5, stemDecayMs: 1.8, stemGain: 0.48,
                bodyFreq: 340, bodyDecayMs: 3.2, bodyGain: 0.24,
                springFreq: 0, springDecayMs: 1, springGain: 0,
                lowpassFreq: 9200, highpassFreq: 220, presenceFreq: 3100, presenceGainDB: 4.0,
                warmthDrive: 1.10, deskReflectionGain: 0.04
            )
        }
    }

    private static func recipe(for profile: MouseSoundProfile) -> MouseRecipe {
        switch profile {
        case .omronCrisp:
            return MouseRecipe(
                durationMs: 22,
                leafFreq: 5400, leafQ: 4.5, leafDecayMs: 1.4, leafGain: 0.92,
                leafToneFreq: 4950, leafToneGain: 0.28,
                bounceDelayMs: 0.72, bounceGain: 0.34,
                shellFreq: 1080, shellQ: 2.8, shellDecayMs: 3.8, shellGain: 0.52,
                bodyFreq: 330, bodyDecayMs: 5.2, bodyGain: 0.36,
                lowpassFreq: 11800, highpassFreq: 155
            )
        case .kailhGM8:
            return MouseRecipe(
                durationMs: 25,
                leafFreq: 4300, leafQ: 3.8, leafDecayMs: 1.8, leafGain: 0.96,
                leafToneFreq: 3850, leafToneGain: 0.32,
                bounceDelayMs: 0.88, bounceGain: 0.30,
                shellFreq: 840, shellQ: 2.6, shellDecayMs: 4.8, shellGain: 0.66,
                bodyFreq: 245, bodyDecayMs: 6.5, bodyGain: 0.52,
                lowpassFreq: 9600, highpassFreq: 115
            )
        case .huanoPinkDot:
            // Enthusiast favorite: crisp, rounded, slightly deeper tactile snap
            return MouseRecipe(
                durationMs: 24,
                leafFreq: 4750, leafQ: 4.2, leafDecayMs: 1.6, leafGain: 0.88,
                leafToneFreq: 4100, leafToneGain: 0.26,
                bounceDelayMs: 0.78, bounceGain: 0.26,
                shellFreq: 960, shellQ: 3.0, shellDecayMs: 4.4, shellGain: 0.60,
                bodyFreq: 280, bodyDecayMs: 5.8, bodyGain: 0.46,
                lowpassFreq: 10200, highpassFreq: 125
            )
        case .razerOptical:
            // Dry, hollow, ultra-fast optical snap
            return MouseRecipe(
                durationMs: 20,
                leafFreq: 6200, leafQ: 5.2, leafDecayMs: 1.2, leafGain: 0.94,
                leafToneFreq: 5750, leafToneGain: 0.34,
                bounceDelayMs: 0.58, bounceGain: 0.22,
                shellFreq: 1420, shellQ: 3.8, shellDecayMs: 3.4, shellGain: 0.58,
                bodyFreq: 390, bodyDecayMs: 4.2, bodyGain: 0.28,
                lowpassFreq: 13200, highpassFreq: 190
            )
        case .magicMouseGlass:
            // Sleek, glossy low-profile glass shell click
            return MouseRecipe(
                durationMs: 19,
                leafFreq: 5100, leafQ: 4.8, leafDecayMs: 1.1, leafGain: 0.76,
                leafToneFreq: 3150, leafToneGain: 0.36,
                bounceDelayMs: 0.60, bounceGain: 0.18,
                shellFreq: 1680, shellQ: 4.2, shellDecayMs: 3.2, shellGain: 0.54,
                bodyFreq: 440, bodyDecayMs: 3.8, bodyGain: 0.24,
                lowpassFreq: 9800, highpassFreq: 210
            )
        case .silentTactile:
            return MouseRecipe(
                durationMs: 22,
                leafFreq: 2100, leafQ: 2.0, leafDecayMs: 2.4, leafGain: 0.42,
                leafToneFreq: 1450, leafToneGain: 0.12,
                bounceDelayMs: 0.92, bounceGain: 0.12,
                shellFreq: 660, shellQ: 2.0, shellDecayMs: 5.4, shellGain: 0.62,
                bodyFreq: 200, bodyDecayMs: 6.8, bodyGain: 0.56,
                lowpassFreq: 3400, highpassFreq: 85
            )
        case .retroMechanical:
            return MouseRecipe(
                durationMs: 28,
                leafFreq: 6500, leafQ: 5.4, leafDecayMs: 2.0, leafGain: 0.94,
                leafToneFreq: 5900, leafToneGain: 0.36,
                bounceDelayMs: 0.66, bounceGain: 0.42,
                shellFreq: 1340, shellQ: 3.8, shellDecayMs: 6.2, shellGain: 0.60,
                bodyFreq: 370, bodyDecayMs: 7.0, bodyGain: 0.42,
                lowpassFreq: 13400, highpassFreq: 175
            )
        }
    }

    private static func stableHash(_ string: String) -> UInt64 {
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        for byte in string.utf8 {
            hash ^= UInt64(byte)
            hash &*= 0x0000_0100_0000_01B3
        }
        return hash
    }

    public static func synthesizeKey(
        profile: KeyboardSoundProfile,
        category: KeyCategory,
        isDown: Bool,
        variant: Int
    ) -> [Float] {
        let base = recipe(for: profile)
        let seed = stableHash(profile.rawValue)
            &+ UInt64(bitPattern: Int64(category.rawValue)) &* 131
            &+ (isDown ? 17 : 97)
            &+ UInt64(bitPattern: Int64(variant)) &* 7919
        var rng = SplitMix64(seed: seed ^ 0x517C_C1B7_2722_0A95)

        let categoryPitchScale: Double
        let extraDurationMs: Double
        let targetPeak: Float
        let bodyMultiplier: Float
        let hasStabilizer: Bool

        switch category {
        case .alpha:
            categoryPitchScale = 1.0
            extraDurationMs = 0
            targetPeak = isDown ? 0.84 : 0.40
            bodyMultiplier = 1.0
            hasStabilizer = false
        case .spacebar:
            categoryPitchScale = 0.67
            extraDurationMs = 16
            targetPeak = isDown ? 0.93 : 0.46
            bodyMultiplier = 1.35
            hasStabilizer = true
        case .enter:
            categoryPitchScale = 0.81
            extraDurationMs = (profile == .vintageTypewriter && isDown) ? 115 : 10
            targetPeak = isDown ? 0.91 : 0.44
            bodyMultiplier = 1.20
            hasStabilizer = true
        case .backspace:
            categoryPitchScale = 0.86
            extraDurationMs = 6
            targetPeak = isDown ? 0.86 : 0.42
            bodyMultiplier = 1.14
            hasStabilizer = true
        case .modifier:
            categoryPitchScale = 0.89
            extraDurationMs = 5
            targetPeak = isDown ? 0.81 : 0.39
            bodyMultiplier = 1.08
            hasStabilizer = false
        }

        let jitterPitch = rng.nextDouble(in: 0.955...1.045)
        let pitchScale = categoryPitchScale * jitterPitch * (isDown ? 1.0 : 1.25)
        let durationMs = (isDown ? base.durationMs : max(14.0, base.durationMs * 0.46)) + extraDurationMs
        let frameCount = max(128, Int((durationMs * 0.001 * sampleRate).rounded()))

        var buffer = [Float](repeating: 0.0, count: frameCount)

        var preClickFilter = BiquadFilter(mode: .bandpass, frequency: base.preClickFreq * pitchScale, q: base.preClickQ, sampleRate: sampleRate)
        var stemFilter = BiquadFilter(mode: .bandpass, frequency: base.stemFreq * pitchScale, q: base.stemQ, sampleRate: sampleRate)
        var bodyNoiseFilter = BiquadFilter(mode: .lowpass, frequency: max(120.0, base.bodyFreq * pitchScale * 2.0), q: 1.0, sampleRate: sampleRate)

        let bottomDelaySec = isDown ? (base.bottomOutDelayMs * 0.001) : 0.0
        let preClickDecay = (isDown ? base.preClickDecayMs : base.preClickDecayMs * 0.55) * 0.001
        let preClickGain: Float = isDown ? base.preClickGain : base.preClickGain * 0.25

        let m1Omega = 2.0 * Double.pi * base.mode1Freq * pitchScale
        let m2Omega = 2.0 * Double.pi * base.mode2Freq * pitchScale
        let m3Omega = 2.0 * Double.pi * base.mode3Freq * pitchScale
        let m1Decay = (isDown ? base.mode1DecayMs : base.mode1DecayMs * 0.55) * 0.001
        let m2Decay = (isDown ? base.mode2DecayMs : base.mode2DecayMs * 0.58) * 0.001
        let m3Decay = (isDown ? base.mode3DecayMs : base.mode3DecayMs * 0.62) * 0.001
        let modalScale: Float = isDown ? 1.0 : 0.62

        let stemDecay = (isDown ? base.stemDecayMs : base.stemDecayMs * 0.55) * 0.001
        let stemGain: Float = isDown ? base.stemGain : base.stemGain * 0.72

        let bodyOmega = 2.0 * Double.pi * base.bodyFreq * pitchScale
        let bodyDropOmega = bodyOmega * 0.52
        let bodyDecay = (isDown ? base.bodyDecayMs : base.bodyDecayMs * 0.42) * 0.001
        let bodyGain: Float = (isDown ? base.bodyGain : base.bodyGain * 0.34) * bodyMultiplier

        let springOmega = 2.0 * Double.pi * base.springFreq * pitchScale
        let springDetuneOmega = 2.0 * Double.pi * (base.springFreq * 1.073) * pitchScale
        let springDecay = base.springDecayMs * 0.001
        let springGain: Float = isDown ? base.springGain : base.springGain * 0.14

        let stabilizerDelaySec = bottomDelaySec + 0.0012
        let attackSec = (profile == .topreElectrostatic) ? 0.00065 : 0.00018
        let attackFrames = max(4, Int(attackSec * sampleRate))
        let fadeOutFrames = max(32, Int(0.003 * sampleRate))
        let addTypewriterBell = (profile == .vintageTypewriter && category == .enter && isDown)

        for i in 0..<frameCount {
            let t = Double(i) / sampleRate
            let noise = rng.nextSignedFloat()

            // Stage 1: Early tactile bump / click-jacket / click-bar
            var preClick: Float = 0.0
            if preClickGain > 0.0 {
                let cEnv = Float(exp(-t / preClickDecay))
                preClick = preClickFilter.process(noise * cEnv) * 3.2 * preClickGain
            }

            // Stage 2 & 3: Stem bottom-out modal cavity resonances + plate/case body thock
            var bottomOut: Float = 0.0
            if t >= bottomDelaySec {
                let tb = t - bottomDelaySec

                // Crisp micro-impulse at exact stem bottom-out contact
                let impactImpulse = Float(exp(-tb / 0.00055)) * 0.35

                // Keycap cavity modal resonances (creates creamy/marbly/woody acoustic timbre)
                let m1 = Float(sin(m1Omega * tb)) * Float(exp(-tb / m1Decay)) * base.mode1Gain
                let m2 = Float(sin(m2Omega * tb + 0.4)) * Float(exp(-tb / m2Decay)) * base.mode2Gain
                let m3 = Float(sin(m3Omega * tb + 1.1)) * Float(exp(-tb / m3Decay)) * base.mode3Gain
                let modal = (m1 + m2 + m3) * modalScale * 0.62

                // Filtered plastic stem transient
                let stem = stemFilter.process(noise * Float(exp(-tb / stemDecay))) * 2.3 * stemGain

                // Low-end plate + case body thock with slight downward pitch bend
                let bodyEnv = Float(exp(-tb / bodyDecay))
                let bodyPhase = bodyOmega * tb - (bodyDropOmega * 0.0038) * (1.0 - exp(-tb / 0.0038))
                let bodyNoise = bodyNoiseFilter.process(noise) * bodyEnv * 0.48
                let body = (Float(sin(bodyPhase)) * bodyEnv * 0.78 + bodyNoise) * bodyGain

                bottomOut = impactImpulse + modal + stem + body
            } else {
                _ = stemFilter.process(0.0)
                _ = bodyNoiseFilter.process(0.0)
            }

            // Stabilizer wire micro-tick on wide keys (spacebar, enter, backspace)
            var stab: Float = 0.0
            if hasStabilizer && isDown && t >= stabilizerDelaySec {
                let ts = t - stabilizerDelaySec
                stab = noise * Float(exp(-ts / 0.0017)) * 0.22
            }

            // Metallic spring resonance (Model M / Box Jade / Typewriter)
            var spring: Float = 0.0
            if springGain > 0.0 && base.springFreq > 0.0 && t >= bottomDelaySec * 0.5 {
                let ts = t - bottomDelaySec * 0.5
                let sEnv = Float(exp(-ts / springDecay))
                spring = (Float(sin(springOmega * ts)) * 0.65 + Float(sin(springDetuneOmega * ts)) * 0.35) * sEnv * springGain
            }

            // Classic typewriter brass carriage return chime
            var bell: Float = 0.0
            if addTypewriterBell && t >= 0.007 {
                let tb = t - 0.007
                let bEnv = Float(exp(-tb / 0.065))
                let f1 = 2349.32
                bell = (Float(sin(2.0 * Double.pi * f1 * tb)) * 0.24 + Float(sin(2.0 * Double.pi * f1 * 2.01 * tb)) * 0.07) * bEnv
            }

            var sample = preClick + bottomOut + stab + spring + bell

            // Subtle warm analog saturation adds tactile punch
            if base.warmthDrive > 1.0 {
                sample = Float(tanh(Double(sample * base.warmthDrive))) / base.warmthDrive
            }

            if i < attackFrames {
                let u = Double(i) / Double(attackFrames)
                sample *= Float(0.5 - 0.5 * cos(Double.pi * u))
            }
            if i >= frameCount - fadeOutFrames {
                let rem = Double(frameCount - 1 - i) / Double(fadeOutFrames)
                sample *= Float(0.5 - 0.5 * cos(Double.pi * rem))
            }
            buffer[i] = sample
        }

        // Subtle early wooden desk reflections (+1.7ms & +3.2ms) for natural physical space
        if isDown && base.deskReflectionGain > 0.0 {
            let d1 = Int(0.0017 * sampleRate)
            let d2 = Int(0.0032 * sampleRate)
            let g1 = base.deskReflectionGain
            let g2 = base.deskReflectionGain * 0.45
            var withDesk = buffer
            for i in 0..<frameCount {
                if i >= d1 { withDesk[i] += buffer[i - d1] * g1 }
                if i >= d2 { withDesk[i] += buffer[i - d2] * g2 }
            }
            buffer = withDesk
        }

        var highpass = BiquadFilter(mode: .highpass, frequency: base.highpassFreq, q: 0.707, sampleRate: sampleRate)
        var presence = BiquadFilter(mode: .peaking(gainDB: base.presenceGainDB), frequency: base.presenceFreq * pitchScale, q: 1.4, sampleRate: sampleRate)
        var lowpass = BiquadFilter(mode: .lowpass, frequency: isDown ? base.lowpassFreq : min(base.lowpassFreq * 1.15, 16000), q: 0.72, sampleRate: sampleRate)

        highpass.processInPlace(&buffer)
        presence.processInPlace(&buffer)
        lowpass.processInPlace(&buffer)

        normalize(&buffer, targetPeak: targetPeak)
        return buffer
    }

    public static func synthesizeMouseClick(
        profile: MouseSoundProfile,
        isDown: Bool,
        variant: Int
    ) -> [Float] {
        let base = recipe(for: profile)
        let seed = stableHash(profile.rawValue)
            &+ (isDown ? 31 : 73)
            &+ UInt64(bitPattern: Int64(variant)) &* 4219
        var rng = SplitMix64(seed: seed ^ 0xA24B_AED4_963E_E407)

        let jitterPitch = rng.nextDouble(in: 0.96...1.04)
        let pitchScale = jitterPitch * (isDown ? 1.0 : 1.19)
        let targetPeak: Float = isDown ? 0.80 : 0.39
        let durationMs = isDown ? base.durationMs : max(14.0, base.durationMs * 0.70)
        let frameCount = max(128, Int((durationMs * 0.001 * sampleRate).rounded()))

        var buffer = [Float](repeating: 0.0, count: frameCount)
        var leafFilter = BiquadFilter(mode: .bandpass, frequency: base.leafFreq * pitchScale, q: base.leafQ, sampleRate: sampleRate)
        var shellFilter = BiquadFilter(mode: .bandpass, frequency: base.shellFreq * pitchScale, q: base.shellQ, sampleRate: sampleRate)

        let leafDecay = base.leafDecayMs * 0.001 * (isDown ? 1.0 : 0.74)
        let shellDecay = base.shellDecayMs * 0.001 * (isDown ? 1.0 : 0.70)
        let bodyDecay = base.bodyDecayMs * 0.001 * (isDown ? 1.0 : 0.62)
        let bounceDelay = base.bounceDelayMs * 0.001
        let leafToneOmega = 2.0 * Double.pi * base.leafToneFreq * pitchScale
        let bodyOmega = 2.0 * Double.pi * base.bodyFreq * pitchScale

        let attackFrames = max(3, Int(0.00011 * sampleRate))
        let fadeOutFrames = max(24, Int(0.0024 * sampleRate))

        for i in 0..<frameCount {
            let t = Double(i) / sampleRate
            let noise = rng.nextSignedFloat()

            // Crisp microswitch leaf snap + subtle metallic dome ring + micro-bounce
            var impulse = Float(exp(-t / leafDecay)) * noise
            if t >= bounceDelay {
                let tb = t - bounceDelay
                impulse += Float(exp(-tb / (leafDecay * 0.62))) * noise * base.bounceGain
            }
            let leaf = leafFilter.process(impulse) * 3.1 * base.leafGain
            let leafTone = Float(sin(leafToneOmega * t)) * Float(exp(-t / (leafDecay * 0.85))) * base.leafToneGain

            let shell = shellFilter.process(noise) * Float(exp(-t / shellDecay)) * 2.3 * base.shellGain
            let body = Float(sin(bodyOmega * t)) * Float(exp(-t / bodyDecay)) * base.bodyGain * (isDown ? 1.0 : 0.52)

            var sample = leaf + leafTone + shell + body

            if i < attackFrames {
                let u = Double(i) / Double(attackFrames)
                sample *= Float(0.5 - 0.5 * cos(Double.pi * u))
            }
            if i >= frameCount - fadeOutFrames {
                let rem = Double(frameCount - 1 - i) / Double(fadeOutFrames)
                sample *= Float(0.5 - 0.5 * cos(Double.pi * rem))
            }
            buffer[i] = sample
        }

        var highpass = BiquadFilter(mode: .highpass, frequency: base.highpassFreq, q: 0.707, sampleRate: sampleRate)
        var lowpass = BiquadFilter(mode: .lowpass, frequency: base.lowpassFreq, q: 0.72, sampleRate: sampleRate)
        highpass.processInPlace(&buffer)
        lowpass.processInPlace(&buffer)

        normalize(&buffer, targetPeak: targetPeak)
        return buffer
    }

    public static func synthesizeScrollTick(isUp: Bool, variant: Int) -> [Float] {
        let seed = (isUp ? UInt64(19) : UInt64(53)) &+ UInt64(bitPattern: Int64(variant)) &* 2909
        var rng = SplitMix64(seed: seed ^ 0xD6E8_FEB8_6659_FD93)

        let dirScale = isUp ? 1.08 : 0.94
        let pitchScale = dirScale * rng.nextDouble(in: 0.96...1.04)
        let durationMs = 13.0
        let frameCount = max(128, Int((durationMs * 0.001 * sampleRate).rounded()))

        var buffer = [Float](repeating: 0.0, count: frameCount)
        var notchFilter = BiquadFilter(mode: .bandpass, frequency: 2400.0 * pitchScale, q: 3.5, sampleRate: sampleRate)
        var tapFilter = BiquadFilter(mode: .bandpass, frequency: 480.0 * pitchScale, q: 2.0, sampleRate: sampleRate)

        let attackFrames = max(3, Int(0.00014 * sampleRate))
        let fadeOutFrames = max(24, Int(0.002 * sampleRate))

        for i in 0..<frameCount {
            let t = Double(i) / sampleRate
            let noise = rng.nextSignedFloat()

            let notchEnv = Float(exp(-t / 0.0018))
            let tapEnv = Float(exp(-t / 0.0035))
            let notch = notchFilter.process(noise) * notchEnv * 2.8
            let tap = tapFilter.process(noise) * tapEnv * 1.9 + Float(sin(2.0 * Double.pi * 440.0 * pitchScale * t)) * tapEnv * 0.28

            var sample = notch * 0.78 + tap * 0.54

            if i < attackFrames {
                let u = Double(i) / Double(attackFrames)
                sample *= Float(0.5 - 0.5 * cos(Double.pi * u))
            }
            if i >= frameCount - fadeOutFrames {
                let rem = Double(frameCount - 1 - i) / Double(fadeOutFrames)
                sample *= Float(0.5 - 0.5 * cos(Double.pi * rem))
            }
            buffer[i] = sample
        }

        var highpass = BiquadFilter(mode: .highpass, frequency: 180.0, q: 0.707, sampleRate: sampleRate)
        var lowpass = BiquadFilter(mode: .lowpass, frequency: 7400.0, q: 0.707, sampleRate: sampleRate)
        highpass.processInPlace(&buffer)
        lowpass.processInPlace(&buffer)

        normalize(&buffer, targetPeak: 0.50)
        return buffer
    }

    /// Subtle, dry, muted dampened knock used when pressing printable keys outside a text field.
    public static func synthesizeNonTextFieldKey(isDown: Bool, variant: Int) -> [Float] {
        let seed = (isDown ? UInt64(101) : UInt64(211)) &+ UInt64(bitPattern: Int64(variant)) &* 3571
        var rng = SplitMix64(seed: seed ^ 0x94D0_49BB_1331_11EB)

        let pitchScale = rng.nextDouble(in: 0.96...1.04) * (isDown ? 1.0 : 1.12)
        let durationMs = isDown ? 26.0 : 14.0
        let frameCount = max(128, Int((durationMs * 0.001 * sampleRate).rounded()))

        var buffer = [Float](repeating: 0.0, count: frameCount)
        var dullKnockFilter = BiquadFilter(mode: .bandpass, frequency: 340.0 * pitchScale, q: 1.8, sampleRate: sampleRate)
        var dryTapFilter = BiquadFilter(mode: .bandpass, frequency: 760.0 * pitchScale, q: 1.6, sampleRate: sampleRate)

        let knockDecay = isDown ? 0.0055 : 0.003
        let tapDecay = isDown ? 0.0022 : 0.0014
        let attackFrames = max(6, Int(0.0005 * sampleRate))
        let fadeOutFrames = max(24, Int(0.003 * sampleRate))

        for i in 0..<frameCount {
            let t = Double(i) / sampleRate
            let noise = rng.nextSignedFloat()

            let knock = dullKnockFilter.process(noise) * Float(exp(-t / knockDecay)) * 2.4
            let tap = dryTapFilter.process(noise) * Float(exp(-t / tapDecay)) * 1.1

            var sample = knock * 0.85 + tap * 0.35

            if i < attackFrames {
                let u = Double(i) / Double(attackFrames)
                sample *= Float(0.5 - 0.5 * cos(Double.pi * u))
            }
            if i >= frameCount - fadeOutFrames {
                let rem = Double(frameCount - 1 - i) / Double(fadeOutFrames)
                sample *= Float(0.5 - 0.5 * cos(Double.pi * rem))
            }
            buffer[i] = sample
        }

        var highpass = BiquadFilter(mode: .highpass, frequency: 75.0, q: 0.707, sampleRate: sampleRate)
        var lowpass = BiquadFilter(mode: .lowpass, frequency: 980.0, q: 0.72, sampleRate: sampleRate)
        highpass.processInPlace(&buffer)
        lowpass.processInPlace(&buffer)

        normalize(&buffer, targetPeak: isDown ? 0.48 : 0.16)
        return buffer
    }

    private static func normalize(_ buffer: inout [Float], targetPeak: Float) {
        var maxAbs: Float = 0.0
        for sample in buffer {
            if !sample.isFinite { continue }
            let a = abs(sample)
            if a > maxAbs { maxAbs = a }
        }
        guard maxAbs > 1e-6 else { return }
        let scale = min(targetPeak / maxAbs, 40.0)
        for i in buffer.indices {
            let v = buffer[i]
            buffer[i] = v.isFinite ? min(max(v * scale, -1.0), 1.0) : 0.0
        }
    }
}

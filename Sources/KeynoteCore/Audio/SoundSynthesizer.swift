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

    /// Returns a uniform Double in `[0, 1)`.
    public mutating func nextUnit() -> Double {
        Double(nextUInt64() >> 11) * (1.0 / 9_007_199_254_740_992.0)
    }

    /// Returns a uniform Float in `[-1, 1]`.
    public mutating func nextSignedFloat() -> Float {
        Float(nextUnit() * 2.0 - 1.0)
    }

    /// Returns a uniform Double in `[low, high]`.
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

/// Physical-modeling synthesizer for mechanical keyboard switches, mouse microswitches, and scroll encoders.
public enum SoundSynthesizer {
    public static let sampleRate: Double = 48_000.0

    private struct SwitchRecipe {
        let durationMs: Double
        let bodyFreq: Double
        let bodyDecayMs: Double
        let bodyGain: Float
        let stemFreq: Double
        let stemQ: Double
        let stemDecayMs: Double
        let stemGain: Float
        let keycapFreq: Double
        let keycapQ: Double
        let keycapDecayMs: Double
        let keycapGain: Float
        let clickDelayMs: Double
        let clickFreq: Double
        let clickQ: Double
        let clickDecayMs: Double
        let clickGain: Float
        let springFreq: Double
        let springDecayMs: Double
        let springGain: Float
        let lowpassFreq: Double
        let highpassFreq: Double
        let presenceFreq: Double
        let presenceGainDB: Double
    }

    private struct MouseRecipe {
        let durationMs: Double
        let leafFreq: Double
        let leafQ: Double
        let leafDecayMs: Double
        let leafGain: Float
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
        case .holyPanda:
            // Deep tactile pop ("marbly" bottom-out + rounded bump)
            return SwitchRecipe(
                durationMs: 44,
                bodyFreq: 195, bodyDecayMs: 11.5, bodyGain: 0.72,
                stemFreq: 980, stemQ: 2.1, stemDecayMs: 6.0, stemGain: 0.65,
                keycapFreq: 2150, keycapQ: 2.6, keycapDecayMs: 4.2, keycapGain: 0.42,
                clickDelayMs: 0.9, clickFreq: 3100, clickQ: 3.2, clickDecayMs: 2.2, clickGain: 0.28,
                springFreq: 0, springDecayMs: 1, springGain: 0,
                lowpassFreq: 5200, highpassFreq: 85,
                presenceFreq: 1450, presenceGainDB: 3.5
            )
        case .cherryMXBlue:
            // Crisp click-jacket snap above a lighter body
            return SwitchRecipe(
                durationMs: 40,
                bodyFreq: 240, bodyDecayMs: 9.0, bodyGain: 0.45,
                stemFreq: 1450, stemQ: 2.4, stemDecayMs: 4.8, stemGain: 0.50,
                keycapFreq: 3100, keycapQ: 3.0, keycapDecayMs: 3.8, keycapGain: 0.50,
                clickDelayMs: 0.65, clickFreq: 5400, clickQ: 4.6, clickDecayMs: 2.0, clickGain: 0.92,
                springFreq: 0, springDecayMs: 1, springGain: 0,
                lowpassFreq: 10500, highpassFreq: 120,
                presenceFreq: 4800, presenceGainDB: 5.5
            )
        case .gateronInkBlack:
            // Smooth, muted, deep lubed linear thock
            return SwitchRecipe(
                durationMs: 48,
                bodyFreq: 155, bodyDecayMs: 13.5, bodyGain: 0.85,
                stemFreq: 680, stemQ: 1.8, stemDecayMs: 6.8, stemGain: 0.58,
                keycapFreq: 1380, keycapQ: 2.0, keycapDecayMs: 4.5, keycapGain: 0.28,
                clickDelayMs: 0, clickFreq: 2000, clickQ: 1.5, clickDecayMs: 1.5, clickGain: 0.0,
                springFreq: 0, springDecayMs: 1, springGain: 0,
                lowpassFreq: 3200, highpassFreq: 65,
                presenceFreq: 750, presenceGainDB: 3.0
            )
        case .topreElectrostatic:
            // Warm, velvety rubber-dome electrostatic "thock"
            return SwitchRecipe(
                durationMs: 52,
                bodyFreq: 140, bodyDecayMs: 15.0, bodyGain: 0.92,
                stemFreq: 560, stemQ: 1.5, stemDecayMs: 7.5, stemGain: 0.54,
                keycapFreq: 1120, keycapQ: 1.8, keycapDecayMs: 4.2, keycapGain: 0.22,
                clickDelayMs: 0.5, clickFreq: 1850, clickQ: 1.6, clickDecayMs: 2.4, clickGain: 0.14,
                springFreq: 0, springDecayMs: 1, springGain: 0,
                lowpassFreq: 2400, highpassFreq: 60,
                presenceFreq: 480, presenceGainDB: 4.0
            )
        case .cherryMXBrown:
            // Subtle light tactile bump, balanced everyday tone
            return SwitchRecipe(
                durationMs: 38,
                bodyFreq: 215, bodyDecayMs: 9.5, bodyGain: 0.58,
                stemFreq: 1120, stemQ: 2.0, stemDecayMs: 5.0, stemGain: 0.50,
                keycapFreq: 2350, keycapQ: 2.4, keycapDecayMs: 3.6, keycapGain: 0.34,
                clickDelayMs: 0.8, clickFreq: 3350, clickQ: 2.6, clickDecayMs: 1.8, clickGain: 0.22,
                springFreq: 0, springDecayMs: 1, springGain: 0,
                lowpassFreq: 5800, highpassFreq: 95,
                presenceFreq: 1700, presenceGainDB: 2.0
            )
        case .ibmModelM:
            // Iconic buckling-spring clack with metallic spring resonance
            return SwitchRecipe(
                durationMs: 68,
                bodyFreq: 230, bodyDecayMs: 13.0, bodyGain: 0.62,
                stemFreq: 1620, stemQ: 2.8, stemDecayMs: 5.5, stemGain: 0.68,
                keycapFreq: 3450, keycapQ: 3.4, keycapDecayMs: 4.5, keycapGain: 0.62,
                clickDelayMs: 0.55, clickFreq: 4400, clickQ: 5.2, clickDecayMs: 2.6, clickGain: 0.88,
                springFreq: 2680, springDecayMs: 24.0, springGain: 0.22,
                lowpassFreq: 9800, highpassFreq: 110,
                presenceFreq: 3600, presenceGainDB: 4.5
            )
        case .vintageTypewriter:
            // Crisp mechanical metal strike bar + resonant carriage body
            return SwitchRecipe(
                durationMs: 76,
                bodyFreq: 280, bodyDecayMs: 14.0, bodyGain: 0.55,
                stemFreq: 1850, stemQ: 3.6, stemDecayMs: 6.2, stemGain: 0.72,
                keycapFreq: 4250, keycapQ: 4.2, keycapDecayMs: 4.8, keycapGain: 0.68,
                clickDelayMs: 0.4, clickFreq: 6100, clickQ: 5.0, clickDecayMs: 3.0, clickGain: 0.90,
                springFreq: 1920, springDecayMs: 28.0, springGain: 0.24,
                lowpassFreq: 12000, highpassFreq: 135,
                presenceFreq: 4200, presenceGainDB: 5.0
            )
        }
    }

    private static func recipe(for profile: MouseSoundProfile) -> MouseRecipe {
        switch profile {
        case .omronCrisp:
            return MouseRecipe(
                durationMs: 22,
                leafFreq: 5200, leafQ: 4.0, leafDecayMs: 1.6, leafGain: 0.90,
                bounceDelayMs: 0.75, bounceGain: 0.34,
                shellFreq: 1050, shellQ: 2.6, shellDecayMs: 4.2, shellGain: 0.52,
                bodyFreq: 340, bodyDecayMs: 5.5, bodyGain: 0.36,
                lowpassFreq: 11500, highpassFreq: 160
            )
        case .kailhGM8:
            // Slightly punchier, heavier-feeling crisp snap
            return MouseRecipe(
                durationMs: 24,
                leafFreq: 4400, leafQ: 3.5, leafDecayMs: 1.9, leafGain: 0.95,
                bounceDelayMs: 0.85, bounceGain: 0.30,
                shellFreq: 860, shellQ: 2.4, shellDecayMs: 5.0, shellGain: 0.65,
                bodyFreq: 260, bodyDecayMs: 6.5, bodyGain: 0.48,
                lowpassFreq: 9600, highpassFreq: 120
            )
        case .silentTactile:
            // Dampened soft thud microswitch
            return MouseRecipe(
                durationMs: 22,
                leafFreq: 2200, leafQ: 2.0, leafDecayMs: 2.4, leafGain: 0.45,
                bounceDelayMs: 0.9, bounceGain: 0.14,
                shellFreq: 680, shellQ: 1.9, shellDecayMs: 5.5, shellGain: 0.62,
                bodyFreq: 210, bodyDecayMs: 6.8, bodyGain: 0.55,
                lowpassFreq: 3800, highpassFreq: 90
            )
        case .retroMechanical:
            // Hollow vintage plastic microswitch with distinct ping
            return MouseRecipe(
                durationMs: 28,
                leafFreq: 6400, leafQ: 5.2, leafDecayMs: 2.1, leafGain: 0.92,
                bounceDelayMs: 0.65, bounceGain: 0.42,
                shellFreq: 1320, shellQ: 3.6, shellDecayMs: 6.4, shellGain: 0.58,
                bodyFreq: 380, bodyDecayMs: 7.0, bodyGain: 0.40,
                lowpassFreq: 13000, highpassFreq: 180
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
            targetPeak = isDown ? 0.82 : 0.41
            bodyMultiplier = 1.0
            hasStabilizer = false
        case .spacebar:
            categoryPitchScale = 0.68
            extraDurationMs = 16
            targetPeak = isDown ? 0.92 : 0.46
            bodyMultiplier = 1.32
            hasStabilizer = true
        case .enter:
            categoryPitchScale = 0.82
            extraDurationMs = (profile == .vintageTypewriter && isDown) ? 110 : 10
            targetPeak = isDown ? 0.90 : 0.44
            bodyMultiplier = 1.18
            hasStabilizer = true
        case .backspace:
            categoryPitchScale = 0.87
            extraDurationMs = 6
            targetPeak = isDown ? 0.85 : 0.42
            bodyMultiplier = 1.12
            hasStabilizer = true
        case .modifier:
            categoryPitchScale = 0.89
            extraDurationMs = 5
            targetPeak = isDown ? 0.80 : 0.40
            bodyMultiplier = 1.08
            hasStabilizer = false
        }

        // Subtle organic variation between variants.
        let jitterPitch = rng.nextDouble(in: 0.955...1.045)
        let pitchScale = categoryPitchScale * jitterPitch * (isDown ? 1.0 : 1.24)
        let durationMs = (isDown ? base.durationMs : max(14.0, base.durationMs * 0.46)) + extraDurationMs
        let frameCount = max(128, Int((durationMs * 0.001 * sampleRate).rounded()))

        var buffer = [Float](repeating: 0.0, count: frameCount)

        var stemFilter = BiquadFilter(mode: .bandpass, frequency: base.stemFreq * pitchScale, q: base.stemQ, sampleRate: sampleRate)
        var capFilter = BiquadFilter(mode: .bandpass, frequency: base.keycapFreq * pitchScale, q: base.keycapQ, sampleRate: sampleRate)
        var clickFilter = BiquadFilter(mode: .bandpass, frequency: base.clickFreq * pitchScale, q: base.clickQ, sampleRate: sampleRate)
        var bodyNoiseFilter = BiquadFilter(mode: .lowpass, frequency: max(120.0, base.bodyFreq * pitchScale * 1.9), q: 1.1, sampleRate: sampleRate)

        let bodyDecay = (isDown ? base.bodyDecayMs : base.bodyDecayMs * 0.45) * 0.001
        let stemDecay = (isDown ? base.stemDecayMs : base.stemDecayMs * 0.55) * 0.001
        let capDecay = (isDown ? base.keycapDecayMs : base.keycapDecayMs * 0.65) * 0.001
        let clickDecay = (isDown ? base.clickDecayMs : base.clickDecayMs * 0.55) * 0.001
        let springDecay = base.springDecayMs * 0.001

        let clickDelaySec = (isDown ? base.clickDelayMs : base.clickDelayMs * 0.5) * 0.001
        let clickGainScale: Float = isDown ? base.clickGain : base.clickGain * 0.28
        let bodyGainScale: Float = (isDown ? base.bodyGain : base.bodyGain * 0.36) * bodyMultiplier
        let stemGainScale: Float = isDown ? base.stemGain : base.stemGain * 0.68
        let capGainScale: Float = isDown ? base.keycapGain : base.keycapGain * 0.85

        let bodyOmega = 2.0 * Double.pi * base.bodyFreq * pitchScale
        let bodyDropOmega = bodyOmega * 0.55
        let springOmega = 2.0 * Double.pi * base.springFreq * pitchScale
        let springDetuneOmega = 2.0 * Double.pi * (base.springFreq * 1.073) * pitchScale
        let springGainScale: Float = isDown ? base.springGain : base.springGain * 0.15

        let stabilizerDelaySec = 0.00115
        let attackFrames = max(4, Int(0.0002 * sampleRate))
        let fadeOutFrames = max(32, Int(0.003 * sampleRate))

        let addTypewriterBell = (profile == .vintageTypewriter && category == .enter && isDown)

        for i in 0..<frameCount {
            let t = Double(i) / sampleRate
            let noise = rng.nextSignedFloat()

            // Initial plastic transient impulse
            let bodyNoise = bodyNoiseFilter.process(noise)
            let bodyEnv = Float(exp(-t / bodyDecay))
            // Subtle downward pitch sweep mimics physical case/plate deflection
            let bodyPhase = bodyOmega * t - (bodyDropOmega * 0.004) * (1.0 - exp(-t / 0.004))
            let bodyTone = Float(sin(bodyPhase)) * bodyEnv * 0.72 + bodyNoise * bodyEnv * 0.55

            let stemEnv = Float(exp(-t / stemDecay))
            let stem = stemFilter.process(noise) * stemEnv * 2.2

            let capEnv = Float(exp(-t / capDecay))
            let cap = capFilter.process(noise) * capEnv * 2.5

            // Click jacket / tactile bump impulse
            var click: Float = 0.0
            if clickGainScale > 0.0 && t >= clickDelaySec {
                let tc = t - clickDelaySec
                let cEnv = Float(exp(-tc / clickDecay))
                let burst = noise * cEnv
                click = clickFilter.process(burst) * 3.1
            } else {
                _ = clickFilter.process(0.0)
            }

            // Secondary stabilizer wire micro-tick for wide keys
            var stab: Float = 0.0
            if hasStabilizer && isDown && t >= stabilizerDelaySec {
                let ts = t - stabilizerDelaySec
                let sEnv = Float(exp(-ts / 0.0019))
                stab = noise * sEnv * 0.24
            }

            // Metallic spring ping (Model M / Typewriter)
            var spring: Float = 0.0
            if springGainScale > 0.0 && base.springFreq > 0.0 {
                let sEnv = Float(exp(-t / springDecay))
                spring = (Float(sin(springOmega * t)) * 0.65 + Float(sin(springDetuneOmega * t)) * 0.35) * sEnv * springGainScale
            }

            // Vintage typewriter carriage return subtle brass chime
            var bell: Float = 0.0
            if addTypewriterBell && t >= 0.006 {
                let tb = t - 0.006
                let bEnv = Float(exp(-tb / 0.062))
                let f1 = 2349.32 // D7
                let f2 = f1 * 2.01
                bell = (Float(sin(2.0 * Double.pi * f1 * tb)) * 0.22 + Float(sin(2.0 * Double.pi * f2 * tb)) * 0.06) * bEnv
            }

            var sample = bodyTone * bodyGainScale
                + stem * stemGainScale
                + cap * capGainScale
                + click * clickGainScale
                + stab
                + spring
                + bell

            // Tiny 0.2ms cosine attack avoids harsh digital clicks
            if i < attackFrames {
                let u = Double(i) / Double(attackFrames)
                sample *= Float(0.5 - 0.5 * cos(Double.pi * u))
            }

            // Smooth tail cosine fade-out
            if i >= frameCount - fadeOutFrames {
                let rem = Double(frameCount - 1 - i) / Double(fadeOutFrames)
                sample *= Float(0.5 - 0.5 * cos(Double.pi * rem))
            }

            buffer[i] = sample
        }

        // Profile shaping filters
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
        let pitchScale = jitterPitch * (isDown ? 1.0 : 1.18)
        let targetPeak: Float = isDown ? 0.78 : 0.40
        let durationMs = isDown ? base.durationMs : max(14.0, base.durationMs * 0.72)
        let frameCount = max(128, Int((durationMs * 0.001 * sampleRate).rounded()))

        var buffer = [Float](repeating: 0.0, count: frameCount)
        var leafFilter = BiquadFilter(mode: .bandpass, frequency: base.leafFreq * pitchScale, q: base.leafQ, sampleRate: sampleRate)
        var shellFilter = BiquadFilter(mode: .bandpass, frequency: base.shellFreq * pitchScale, q: base.shellQ, sampleRate: sampleRate)

        let leafDecay = base.leafDecayMs * 0.001 * (isDown ? 1.0 : 0.75)
        let shellDecay = base.shellDecayMs * 0.001 * (isDown ? 1.0 : 0.72)
        let bodyDecay = base.bodyDecayMs * 0.001 * (isDown ? 1.0 : 0.65)
        let bounceDelay = base.bounceDelayMs * 0.001
        let bodyOmega = 2.0 * Double.pi * base.bodyFreq * pitchScale

        let attackFrames = max(3, Int(0.00012 * sampleRate))
        let fadeOutFrames = max(24, Int(0.0025 * sampleRate))

        for i in 0..<frameCount {
            let t = Double(i) / sampleRate
            let noise = rng.nextSignedFloat()

            // Crisp microswitch leaf snap + subtle micro-bounce
            var impulse = Float(exp(-t / leafDecay)) * noise
            if t >= bounceDelay {
                let tb = t - bounceDelay
                impulse += Float(exp(-tb / (leafDecay * 0.65))) * noise * base.bounceGain
            }
            let leaf = leafFilter.process(impulse) * 3.0 * base.leafGain

            let shellEnv = Float(exp(-t / shellDecay))
            let shell = shellFilter.process(noise) * shellEnv * 2.3 * base.shellGain

            let bodyEnv = Float(exp(-t / bodyDecay))
            let body = Float(sin(bodyOmega * t)) * bodyEnv * base.bodyGain * (isDown ? 1.0 : 0.55)

            var sample = leaf + shell + body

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
        var notchFilter = BiquadFilter(mode: .bandpass, frequency: 2350.0 * pitchScale, q: 3.4, sampleRate: sampleRate)
        var tapFilter = BiquadFilter(mode: .bandpass, frequency: 470.0 * pitchScale, q: 2.0, sampleRate: sampleRate)

        let attackFrames = max(3, Int(0.00015 * sampleRate))
        let fadeOutFrames = max(24, Int(0.002 * sampleRate))

        for i in 0..<frameCount {
            let t = Double(i) / sampleRate
            let noise = rng.nextSignedFloat()

            let notchEnv = Float(exp(-t / 0.0019))
            let tapEnv = Float(exp(-t / 0.0036))
            let notch = notchFilter.process(noise) * notchEnv * 2.8
            let tap = tapFilter.process(noise) * tapEnv * 1.9 + Float(sin(2.0 * Double.pi * 430.0 * pitchScale * t)) * tapEnv * 0.25

            var sample = notch * 0.78 + tap * 0.52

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
        var lowpass = BiquadFilter(mode: .lowpass, frequency: 7200.0, q: 0.707, sampleRate: sampleRate)
        highpass.processInPlace(&buffer)
        lowpass.processInPlace(&buffer)

        normalize(&buffer, targetPeak: 0.48)
        return buffer
    }

    /// Distinct, soft hollow tonal "bop" used when pressing printable keys outside a text field,
    /// immediately distinguishable from crisp mechanical switch clacks/thocks.
    public static func synthesizeNonTextFieldKey(isDown: Bool, variant: Int) -> [Float] {
        let seed = (isDown ? UInt64(101) : UInt64(211)) &+ UInt64(bitPattern: Int64(variant)) &* 3571
        var rng = SplitMix64(seed: seed ^ 0x94D0_49BB_1331_11EB)

        let pitchScale = rng.nextDouble(in: 0.98...1.02)
        let durationMs = isDown ? 46.0 : 18.0
        let frameCount = max(128, Int((durationMs * 0.001 * sampleRate).rounded()))

        var buffer = [Float](repeating: 0.0, count: frameCount)

        // Clean downward-gliding hollow wood/marimba-like "bop" (480Hz -> 270Hz) with soft overtone
        let startFreq = (isDown ? 485.0 : 340.0) * pitchScale
        let endFreq = (isDown ? 265.0 : 240.0) * pitchScale
        let glideTau = 0.011
        let bodyDecay = isDown ? 0.014 : 0.0055
        let overtoneDecay = isDown ? 0.0075 : 0.003

        var phase1 = 0.0
        var phase2 = 0.0
        let attackFrames = max(8, Int(0.0008 * sampleRate))
        let fadeOutFrames = max(32, Int(0.004 * sampleRate))

        for i in 0..<frameCount {
            let t = Double(i) / sampleRate
            let instFreq = endFreq + (startFreq - endFreq) * exp(-t / glideTau)
            phase1 += 2.0 * Double.pi * instFreq / sampleRate
            phase2 += 2.0 * Double.pi * (instFreq * 1.505) / sampleRate

            let env1 = Float(exp(-t / bodyDecay))
            let env2 = Float(exp(-t / overtoneDecay))
            let subtleKnock = rng.nextSignedFloat() * Float(exp(-t / 0.0018)) * 0.10

            var sample = Float(sin(phase1)) * env1 * 0.85
                + Float(sin(phase2)) * env2 * 0.28
                + subtleKnock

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

        var highpass = BiquadFilter(mode: .highpass, frequency: 120.0, q: 0.707, sampleRate: sampleRate)
        var lowpass = BiquadFilter(mode: .lowpass, frequency: 1400.0, q: 0.707, sampleRate: sampleRate)
        highpass.processInPlace(&buffer)
        lowpass.processInPlace(&buffer)

        normalize(&buffer, targetPeak: isDown ? 0.62 : 0.18)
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

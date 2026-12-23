import Foundation

public struct SoundDescriptor: Sendable {
    public let offset: Int
    public let count: Int
}

/// Immutable, pre-rendered flat PCM sample bank indexed by integer `soundID`
/// for zero-allocation, zero-ARC reads inside the real-time audio render callback.
public final class SoundBank: @unchecked Sendable {
    public static let keyDownVariants = 4
    public static let keyUpVariants = 2
    public static let mouseDownVariants = 3
    public static let mouseUpVariants = 2
    public static let scrollVariants = 3
    public static let nonTextDownVariants = 3
    public static let nonTextUpVariants = 2

    public let sampleRate: Double
    public let samples: [Float]
    public let descriptors: [SoundDescriptor]

    private let keyDownBaseOffset: Int
    private let keyUpBaseOffset: Int
    private let mouseDownBaseOffset: Int
    private let mouseUpBaseOffset: Int
    private let scrollUpBaseOffset: Int
    private let scrollDownBaseOffset: Int
    private let nonTextDownBaseOffset: Int
    private let nonTextUpBaseOffset: Int

    public init() {
        self.sampleRate = SoundSynthesizer.sampleRate
        var flatSamples: [Float] = []
        flatSamples.reserveCapacity(480_000)
        var table: [SoundDescriptor] = []
        table.reserveCapacity(512)

        func append(_ buffer: [Float]) {
            let offset = flatSamples.count
            flatSamples.append(contentsOf: buffer)
            table.append(SoundDescriptor(offset: offset, count: buffer.count))
        }

        // 1. Key Down
        self.keyDownBaseOffset = table.count
        for profile in KeyboardSoundProfile.allCases {
            for category in KeyCategory.allCases {
                for variant in 0..<Self.keyDownVariants {
                    append(SoundSynthesizer.synthesizeKey(profile: profile, category: category, isDown: true, variant: variant))
                }
            }
        }

        // 2. Key Up
        self.keyUpBaseOffset = table.count
        for profile in KeyboardSoundProfile.allCases {
            for category in KeyCategory.allCases {
                for variant in 0..<Self.keyUpVariants {
                    append(SoundSynthesizer.synthesizeKey(profile: profile, category: category, isDown: false, variant: variant))
                }
            }
        }

        // 3. Mouse Down
        self.mouseDownBaseOffset = table.count
        for profile in MouseSoundProfile.allCases {
            for variant in 0..<Self.mouseDownVariants {
                append(SoundSynthesizer.synthesizeMouseClick(profile: profile, isDown: true, variant: variant))
            }
        }

        // 4. Mouse Up
        self.mouseUpBaseOffset = table.count
        for profile in MouseSoundProfile.allCases {
            for variant in 0..<Self.mouseUpVariants {
                append(SoundSynthesizer.synthesizeMouseClick(profile: profile, isDown: false, variant: variant))
            }
        }

        // 5. Scroll Up
        self.scrollUpBaseOffset = table.count
        for variant in 0..<Self.scrollVariants {
            append(SoundSynthesizer.synthesizeScrollTick(isUp: true, variant: variant))
        }

        // 6. Scroll Down
        self.scrollDownBaseOffset = table.count
        for variant in 0..<Self.scrollVariants {
            append(SoundSynthesizer.synthesizeScrollTick(isUp: false, variant: variant))
        }

        // 7. Non-text-field Key Down / Up
        self.nonTextDownBaseOffset = table.count
        for variant in 0..<Self.nonTextDownVariants {
            append(SoundSynthesizer.synthesizeNonTextFieldKey(isDown: true, variant: variant))
        }
        self.nonTextUpBaseOffset = table.count
        for variant in 0..<Self.nonTextUpVariants {
            append(SoundSynthesizer.synthesizeNonTextFieldKey(isDown: false, variant: variant))
        }

        self.samples = flatSamples
        self.descriptors = table
    }

    public var soundCount: Int {
        descriptors.count
    }

    public func keySoundID(
        profile: KeyboardSoundProfile,
        category: KeyCategory,
        isDown: Bool,
        variantIndex: Int
    ) -> Int {
        let profileIndex = Self.profileIndex(profile)
        let catIndex = category.rawValue
        let catCount = KeyCategory.allCases.count
        if isDown {
            let v = abs(variantIndex) % Self.keyDownVariants
            return keyDownBaseOffset + ((profileIndex * catCount) + catIndex) * Self.keyDownVariants + v
        } else {
            let v = abs(variantIndex) % Self.keyUpVariants
            return keyUpBaseOffset + ((profileIndex * catCount) + catIndex) * Self.keyUpVariants + v
        }
    }

    public func mouseSoundID(
        profile: MouseSoundProfile,
        isDown: Bool,
        variantIndex: Int
    ) -> Int {
        let profileIndex = Self.mouseProfileIndex(profile)
        if isDown {
            let v = abs(variantIndex) % Self.mouseDownVariants
            return mouseDownBaseOffset + profileIndex * Self.mouseDownVariants + v
        } else {
            let v = abs(variantIndex) % Self.mouseUpVariants
            return mouseUpBaseOffset + profileIndex * Self.mouseUpVariants + v
        }
    }

    public func scrollSoundID(isUp: Bool, variantIndex: Int) -> Int {
        let v = abs(variantIndex) % Self.scrollVariants
        return (isUp ? scrollUpBaseOffset : scrollDownBaseOffset) + v
    }

    public func nonTextFieldSoundID(isDown: Bool, variantIndex: Int) -> Int {
        if isDown {
            let v = abs(variantIndex) % Self.nonTextDownVariants
            return nonTextDownBaseOffset + v
        } else {
            let v = abs(variantIndex) % Self.nonTextUpVariants
            return nonTextUpBaseOffset + v
        }
    }

    private static func profileIndex(_ profile: KeyboardSoundProfile) -> Int {
        switch profile {
        case .cherryMXRed: return 0
        case .creamyPEFoam: return 1
        case .bobaU4T: return 2
        case .holyPanda: return 3
        case .gateronInkBlack: return 4
        case .cherryMXBlue: return 5
        case .kailhBoxJade: return 6
        case .topreElectrostatic: return 7
        case .cherryMXBrown: return 8
        case .ibmModelM: return 9
        case .vintageTypewriter: return 10
        case .macBookScissor: return 11
        }
    }

    private static func mouseProfileIndex(_ profile: MouseSoundProfile) -> Int {
        switch profile {
        case .omronCrisp: return 0
        case .kailhGM8: return 1
        case .huanoPinkDot: return 2
        case .razerOptical: return 3
        case .magicMouseGlass: return 4
        case .silentTactile: return 5
        case .retroMechanical: return 6
        }
    }
}

import Foundation

public enum KeyboardSoundProfile: String, CaseIterable, Codable, Sendable, Identifiable {
    case cherryMXRed
    case creamyPEFoam
    case bobaU4T
    case holyPanda
    case gateronInkBlack
    case cherryMXBlue
    case kailhBoxJade
    case topreElectrostatic
    case cherryMXBrown
    case ibmModelM
    case vintageTypewriter
    case macBookScissor

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .cherryMXRed: return "Classic Mechanical (MX Red)"
        case .creamyPEFoam: return "Creamy PE-Foam (Marbly)"
        case .bobaU4T: return "Boba U4T (Tactile Thock)"
        case .holyPanda: return "Holy Panda (Poppy Clack)"
        case .gateronInkBlack: return "Gateron Ink Black (Deep Muted)"
        case .cherryMXBlue: return "Cherry MX Blue (Clicky)"
        case .kailhBoxJade: return "Kailh Box Jade (Heavy Clickbar)"
        case .topreElectrostatic: return "Topre Electrostatic (Rubbery Thock)"
        case .cherryMXBrown: return "Cherry MX Brown (Light Office)"
        case .ibmModelM: return "IBM Model M (Buckling Spring)"
        case .vintageTypewriter: return "Vintage Typewriter"
        case .macBookScissor: return "MacBook Scissor (Flat Laptop)"
        }
    }
}

public enum MouseSoundProfile: String, CaseIterable, Codable, Sendable, Identifiable {
    case omronCrisp
    case kailhGM8
    case huanoPinkDot
    case razerOptical
    case magicMouseGlass
    case silentTactile
    case retroMechanical

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .omronCrisp: return "Omron Crisp (Gaming)"
        case .kailhGM8: return "Kailh GM 8.0 (Crisp Heavy)"
        case .huanoPinkDot: return "Huano Pink Dot (Rounded)"
        case .razerOptical: return "Razer Optical (Snappy)"
        case .magicMouseGlass: return "Magic Mouse (Glass Click)"
        case .silentTactile: return "Silent Tactile (Muted)"
        case .retroMechanical: return "Retro Mechanical (Vintage)"
        }
    }
}

public enum KeyCategory: Int, CaseIterable, Sendable {
    case alpha = 0
    case spacebar = 1
    case enter = 2
    case backspace = 3
    case modifier = 4
}

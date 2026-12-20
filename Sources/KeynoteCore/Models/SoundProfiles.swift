import Foundation

public enum KeyboardSoundProfile: String, CaseIterable, Codable, Sendable, Identifiable {
    case holyPanda
    case cherryMXBlue
    case gateronInkBlack
    case topreElectrostatic
    case cherryMXBrown
    case ibmModelM
    case vintageTypewriter

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .holyPanda: return "Holy Panda (Tactile)"
        case .cherryMXBlue: return "Cherry MX Blue (Clicky)"
        case .gateronInkBlack: return "Gateron Ink Black (Linear)"
        case .topreElectrostatic: return "Topre Electrostatic (Thock)"
        case .cherryMXBrown: return "Cherry MX Brown (Light Tactile)"
        case .ibmModelM: return "IBM Model M (Buckling Spring)"
        case .vintageTypewriter: return "Vintage Typewriter"
        }
    }
}

public enum MouseSoundProfile: String, CaseIterable, Codable, Sendable, Identifiable {
    case omronCrisp
    case kailhGM8
    case silentTactile
    case retroMechanical

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .omronCrisp: return "Omron Crisp"
        case .kailhGM8: return "Kailh GM 8.0"
        case .silentTactile: return "Silent Tactile"
        case .retroMechanical: return "Retro Mechanical"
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

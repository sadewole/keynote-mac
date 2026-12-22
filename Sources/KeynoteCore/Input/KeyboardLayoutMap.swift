import Foundation

/// Maps macOS virtual key codes (ANSI / ISO / MacBook keyboards) to physical stereo pan,
/// key category, and device-dependent modifier bitmasks.
public enum KeyboardLayoutMap {
    /// Device-dependent modifier flag bitmasks from IOKit (`IOLLEvent.h`).
    public static let nxDeviceLControlKeyMask: UInt64 = 0x0000_0001
    public static let nxDeviceLShiftKeyMask: UInt64   = 0x0000_0002
    public static let nxDeviceRShiftKeyMask: UInt64   = 0x0000_0004
    public static let nxDeviceLCmdKeyMask: UInt64     = 0x0000_0008
    public static let nxDeviceRCmdKeyMask: UInt64     = 0x0000_0010
    public static let nxDeviceLAltKeyMask: UInt64     = 0x0000_0020
    public static let nxDeviceRAltKeyMask: UInt64     = 0x0000_0040
    public static let nxDeviceRControlKeyMask: UInt64 = 0x0000_2000
    public static let nxCapsLockFlagMask: UInt64      = 0x0001_0000
    public static let nxSecondaryFnFlagMask: UInt64   = 0x0080_0000

    public static func category(forKeyCode keyCode: UInt16) -> KeyCategory {
        switch keyCode {
        case 49:
            return .spacebar
        case 36, 76: // Return, Numpad Enter
            return .enter
        case 51, 117: // Delete (Backspace), Forward Delete
            return .backspace
        case 54, 55, 56, 57, 58, 59, 60, 61, 62, 63:
            return .modifier
        default:
            return .alpha
        }
    }

    /// Returns `true` for printable character keys (letters, numbers, punctuation, space, backspace)
    /// where pressing outside a text input should play the distinct non-text-field sound.
    /// Navigation, Escape, Tab, Return, Function, and Modifier keys return `false`.
    public static func isPrintableTypingKey(_ keyCode: UInt16) -> Bool {
        switch keyCode {
        case 36, 48, 53, 54...63, 71, 76, 96...101, 103, 109, 111, 114...126:
            return false
        default:
            return true
        }
    }

    public static func modifierMask(forKeyCode keyCode: UInt16) -> UInt64? {
        switch keyCode {
        case 54: return nxDeviceRCmdKeyMask
        case 55: return nxDeviceLCmdKeyMask
        case 56: return nxDeviceLShiftKeyMask
        case 57: return nxCapsLockFlagMask
        case 58: return nxDeviceLAltKeyMask
        case 59: return nxDeviceLControlKeyMask
        case 60: return nxDeviceRShiftKeyMask
        case 61: return nxDeviceRAltKeyMask
        case 62: return nxDeviceRControlKeyMask
        case 63: return nxSecondaryFnFlagMask
        default: return nil
        }
    }

    /// Physical left-to-right stereo pan in `[-0.72, +0.72]`.
    public static func pan(forKeyCode keyCode: UInt16) -> Float {
        if let mapped = panTable[keyCode] {
            return mapped
        }
        return 0.0
    }

    private static let panTable: [UInt16: Float] = [
        // Escape & Function row
        53: -0.72, // Esc
        122: -0.60, // F1
        120: -0.49, // F2
        99: -0.38,  // F3
        118: -0.27, // F4
        96: -0.16,  // F5
        97: -0.05,  // F6
        98: 0.06,   // F7
        100: 0.17,  // F8
        101: 0.28,  // F9
        109: 0.39,  // F10
        103: 0.50,  // F11
        111: 0.62,  // F12

        // Number row
        50: -0.72, // `
        18: -0.62, // 1
        19: -0.51, // 2
        20: -0.40, // 3
        21: -0.29, // 4
        23: -0.18, // 5
        22: -0.07, // 6
        26: 0.04,  // 7
        28: 0.15,  // 8
        25: 0.26,  // 9
        29: 0.37,  // 0
        27: 0.48,  // -
        24: 0.59,  // =
        51: 0.70,  // Delete (Backspace)

        // Top alpha row
        48: -0.70, // Tab
        12: -0.57, // Q
        13: -0.46, // W
        14: -0.35, // E
        15: -0.24, // R
        17: -0.13, // T
        16: -0.01, // Y
        32: 0.10,  // U
        34: 0.21,  // I
        31: 0.32,  // O
        35: 0.43,  // P
        33: 0.54,  // [
        30: 0.63,  // ]
        42: 0.72,  // \

        // Home row
        57: -0.70, // Caps Lock
        0: -0.54,  // A
        1: -0.43,  // S
        2: -0.32,  // D
        3: -0.21,  // F
        5: -0.10,  // G
        4: 0.02,   // H
        38: 0.13,  // J
        40: 0.24,  // K
        37: 0.35,  // L
        41: 0.46,  // ;
        39: 0.57,  // '
        36: 0.68,  // Return

        // Bottom alpha row
        56: -0.68, // Left Shift
        10: -0.60, // ISO Section
        6: -0.49,  // Z
        7: -0.38,  // X
        8: -0.27,  // C
        9: -0.16,  // V
        11: -0.04, // B
        45: 0.07,  // N
        46: 0.18,  // M
        43: 0.29,  // ,
        47: 0.40,  // .
        44: 0.51,  // /
        60: 0.66,  // Right Shift

        // Bottom modifier row
        63: -0.72, // Fn
        59: -0.62, // Left Control
        58: -0.50, // Left Option
        55: -0.36, // Left Command
        49: 0.00,  // Space
        54: 0.36,  // Right Command
        61: 0.50,  // Right Option
        62: 0.60,  // Right Control

        // Arrows & Navigation
        123: 0.58, // Left Arrow
        125: 0.64, // Down Arrow
        126: 0.64, // Up Arrow
        124: 0.72, // Right Arrow
        117: 0.68, // Forward Delete
        115: 0.65, // Home
        119: 0.65, // End
        116: 0.70, // Page Up
        121: 0.70, // Page Down

        // Numpad
        71: 0.62, 81: 0.66, 75: 0.69, 67: 0.72,
        89: 0.64, 91: 0.67, 92: 0.70, 78: 0.72,
        86: 0.64, 87: 0.67, 88: 0.70, 69: 0.72,
        83: 0.64, 84: 0.67, 85: 0.70, 76: 0.72,
        82: 0.65, 65: 0.70
    ]
}

import Foundation
import os

public struct SettingsSnapshot: Sendable, Equatable {
    public var mouseClickEnabled: Bool
    public var mouseScrollEnabled: Bool
    public var keyPressEnabled: Bool
    public var spatialAudioEnabled: Bool
    public var randomizedPitchEnabled: Bool
    public var mouseSoundProfile: MouseSoundProfile
    public var keyboardSoundProfile: KeyboardSoundProfile
    public var volume: Float

    public init(
        mouseClickEnabled: Bool = true,
        mouseScrollEnabled: Bool = true,
        keyPressEnabled: Bool = true,
        spatialAudioEnabled: Bool = false,
        randomizedPitchEnabled: Bool = false,
        mouseSoundProfile: MouseSoundProfile = .razerOptical,
        keyboardSoundProfile: KeyboardSoundProfile = .cherryMXRed,
        volume: Float = 0.25
    ) {
        self.mouseClickEnabled = mouseClickEnabled
        self.mouseScrollEnabled = mouseScrollEnabled
        self.keyPressEnabled = keyPressEnabled
        self.spatialAudioEnabled = spatialAudioEnabled
        self.randomizedPitchEnabled = randomizedPitchEnabled
        self.mouseSoundProfile = mouseSoundProfile
        self.keyboardSoundProfile = keyboardSoundProfile
        self.volume = Self.clampVolume(volume)
    }

    public var anySoundEnabled: Bool {
        mouseClickEnabled || mouseScrollEnabled || keyPressEnabled
    }

    public static func clampVolume(_ value: Float) -> Float {
        if !value.isFinite { return 0.25 }
        return min(max(value, 0.0), 1.0)
    }
}

public final class AppSettings: @unchecked Sendable {
    private enum Keys {
        static let mouseClickEnabled = "keynote.mouseClickEnabled"
        static let mouseScrollEnabled = "keynote.mouseScrollEnabled"
        static let keyPressEnabled = "keynote.keyPressEnabled"
        static let spatialAudioEnabled = "keynote.spatialAudioEnabled"
        static let randomizedPitchEnabled = "keynote.randomizedPitchEnabled"
        static let mouseSoundProfile = "keynote.mouseSoundProfile"
        static let keyboardSoundProfile = "keynote.keyboardSoundProfile"
        static let volume = "keynote.volume"
    }

    private let defaults: UserDefaults
    private let lock: OSAllocatedUnfairLock<SettingsSnapshot>

    public init(userDefaults: UserDefaults = .standard) {
        self.defaults = userDefaults

        let loaded = SettingsSnapshot(
            mouseClickEnabled: userDefaults.object(forKey: Keys.mouseClickEnabled) as? Bool ?? true,
            mouseScrollEnabled: userDefaults.object(forKey: Keys.mouseScrollEnabled) as? Bool ?? true,
            keyPressEnabled: userDefaults.object(forKey: Keys.keyPressEnabled) as? Bool ?? true,
            spatialAudioEnabled: userDefaults.object(forKey: Keys.spatialAudioEnabled) as? Bool ?? false,
            randomizedPitchEnabled: userDefaults.object(forKey: Keys.randomizedPitchEnabled) as? Bool ?? false,
            mouseSoundProfile: (userDefaults.string(forKey: Keys.mouseSoundProfile)).flatMap(MouseSoundProfile.init(rawValue:)) ?? .razerOptical,
            keyboardSoundProfile: (userDefaults.string(forKey: Keys.keyboardSoundProfile)).flatMap(KeyboardSoundProfile.init(rawValue:)) ?? .cherryMXRed,
            volume: userDefaults.object(forKey: Keys.volume) as? Float ?? 0.25
        )
        self.lock = OSAllocatedUnfairLock(initialState: loaded)
    }

    public var snapshot: SettingsSnapshot {
        lock.withLock { $0 }
    }

    public var anySoundEnabled: Bool {
        snapshot.anySoundEnabled
    }

    public var mouseClickEnabled: Bool {
        get { snapshot.mouseClickEnabled }
        set { update { $0.mouseClickEnabled = newValue }; defaults.set(newValue, forKey: Keys.mouseClickEnabled) }
    }

    public var mouseScrollEnabled: Bool {
        get { snapshot.mouseScrollEnabled }
        set { update { $0.mouseScrollEnabled = newValue }; defaults.set(newValue, forKey: Keys.mouseScrollEnabled) }
    }

    public var keyPressEnabled: Bool {
        get { snapshot.keyPressEnabled }
        set { update { $0.keyPressEnabled = newValue }; defaults.set(newValue, forKey: Keys.keyPressEnabled) }
    }

    public var spatialAudioEnabled: Bool {
        get { snapshot.spatialAudioEnabled }
        set { update { $0.spatialAudioEnabled = newValue }; defaults.set(newValue, forKey: Keys.spatialAudioEnabled) }
    }

    public var randomizedPitchEnabled: Bool {
        get { snapshot.randomizedPitchEnabled }
        set { update { $0.randomizedPitchEnabled = newValue }; defaults.set(newValue, forKey: Keys.randomizedPitchEnabled) }
    }

    public var mouseSoundProfile: MouseSoundProfile {
        get { snapshot.mouseSoundProfile }
        set { update { $0.mouseSoundProfile = newValue }; defaults.set(newValue.rawValue, forKey: Keys.mouseSoundProfile) }
    }

    public var keyboardSoundProfile: KeyboardSoundProfile {
        get { snapshot.keyboardSoundProfile }
        set { update { $0.keyboardSoundProfile = newValue }; defaults.set(newValue.rawValue, forKey: Keys.keyboardSoundProfile) }
    }

    public var volume: Float {
        get { snapshot.volume }
        set {
            let clamped = SettingsSnapshot.clampVolume(newValue)
            update { $0.volume = clamped }
            defaults.set(clamped, forKey: Keys.volume)
        }
    }

    private func update(_ body: (inout SettingsSnapshot) -> Void) {
        lock.withLockUnchecked(body)
    }
}

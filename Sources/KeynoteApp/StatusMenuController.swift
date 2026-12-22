import AppKit
import KeynoteCore

@MainActor
final class VolumeSliderMenuView: NSView {
    private let slider = NSSlider(value: 0.75, minValue: 0.0, maxValue: 1.0, target: nil, action: nil)
    private let valueLabel = NSTextField(labelWithString: "75%")
    private let onChange: (Float) -> Void

    init(initialVolume: Float, onChange: @escaping (Float) -> Void) {
        self.onChange = onChange
        super.init(frame: NSRect(x: 0, y: 0, width: 220, height: 34))

        slider.isContinuous = true
        slider.doubleValue = Double(initialVolume)
        slider.target = self
        slider.action = #selector(sliderChanged(_:))
        slider.translatesAutoresizingMaskIntoConstraints = false

        valueLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        valueLabel.textColor = .secondaryLabelColor
        valueLabel.alignment = .right
        valueLabel.translatesAutoresizingMaskIntoConstraints = false

        addSubview(slider)
        addSubview(valueLabel)

        NSLayoutConstraint.activate([
            slider.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            slider.centerYAnchor.constraint(equalTo: centerYAnchor),
            slider.trailingAnchor.constraint(equalTo: valueLabel.leadingAnchor, constant: -10),

            valueLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
            valueLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            valueLabel.widthAnchor.constraint(equalToConstant: 36)
        ])

        updateLabel(volume: initialVolume)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setVolume(_ volume: Float) {
        slider.doubleValue = Double(volume)
        updateLabel(volume: volume)
    }

    @objc private func sliderChanged(_ sender: NSSlider) {
        let value = Float(sender.doubleValue)
        updateLabel(volume: value)
        onChange(value)
    }

    private func updateLabel(volume: Float) {
        let percent = Int((volume * 100.0).rounded())
        valueLabel.stringValue = percent == 0 ? "Mute" : "\(percent)%"
    }
}

@MainActor
final class StatusMenuController: NSObject, NSMenuDelegate {
    private let settings: AppSettings
    private let audioEngine: AudioEngine
    private let hasInputPermission: () -> Bool
    private let hasAccessibilityPermission: () -> Bool
    private let onRequestPermission: () -> Void
    private let onRequestAccessibility: () -> Void
    private let onSettingsChanged: () -> Void

    private let statusItem: NSStatusItem
    private let menu = NSMenu()

    private let mouseClickItem = NSMenuItem()
    private let mouseScrollItem = NSMenuItem()
    private let keyPressItem = NSMenuItem()
    private let spatialAudioItem = NSMenuItem()
    private let randomizedPitchItem = NSMenuItem()
    private let mouseSoundsItem = NSMenuItem()
    private let keyboardSoundsItem = NSMenuItem()
    private let volumeItem = NSMenuItem()
    private let permissionItem = NSMenuItem()
    private let accessibilityItem = NSMenuItem()
    private let testSoundItem = NSMenuItem()
    private let launchAtLoginItem = NSMenuItem()

    private let mouseSoundsMenu = NSMenu()
    private let keyboardSoundsMenu = NSMenu()
    private let volumeMenu = NSMenu()
    private var volumeSliderView: VolumeSliderMenuView?
    private var volumePresetItems: [(value: Float, item: NSMenuItem)] = []

    init(
        settings: AppSettings,
        audioEngine: AudioEngine,
        hasInputPermission: @escaping () -> Bool,
        hasAccessibilityPermission: @escaping () -> Bool,
        onRequestPermission: @escaping () -> Void,
        onRequestAccessibility: @escaping () -> Void,
        onSettingsChanged: @escaping () -> Void
    ) {
        self.settings = settings
        self.audioEngine = audioEngine
        self.hasInputPermission = hasInputPermission
        self.hasAccessibilityPermission = hasAccessibilityPermission
        self.onRequestPermission = onRequestPermission
        self.onRequestAccessibility = onRequestAccessibility
        self.onSettingsChanged = onSettingsChanged
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        super.init()

        buildMenu()
        menu.delegate = self
        statusItem.menu = menu
        refreshUI()
    }

    func refreshUI() {
        let snap = settings.snapshot

        // Status bar logo reflects active & unmuted state cleanly.
        if let button = statusItem.button {
            let active = snap.anySoundEnabled && snap.volume > 0.001
            button.image = KeynoteLogo.statusBarImage(isActive: active)
            button.toolTip = active ? "Keynote — Active" : "Keynote — Paused"
        }

        // Main toggles
        mouseClickItem.state = snap.mouseClickEnabled ? .on : .off
        mouseScrollItem.state = snap.mouseScrollEnabled ? .on : .off
        keyPressItem.state = snap.keyPressEnabled ? .on : .off
        spatialAudioItem.state = snap.spatialAudioEnabled ? .on : .off
        randomizedPitchItem.state = snap.randomizedPitchEnabled ? .on : .off

        // Mouse Click Sounds submenu
        for item in mouseSoundsMenu.items {
            if let raw = item.representedObject as? String,
               let profile = MouseSoundProfile(rawValue: raw) {
                item.state = (profile == snap.mouseSoundProfile) ? .on : .off
            }
        }

        // Keyboard Sounds submenu
        for item in keyboardSoundsMenu.items {
            if let raw = item.representedObject as? String,
               let profile = KeyboardSoundProfile(rawValue: raw) {
                item.state = (profile == snap.keyboardSoundProfile) ? .on : .off
            }
        }

        // Volume submenu
        volumeSliderView?.setVolume(snap.volume)
        volumeItem.image = symbolImage(volumeSymbolName(for: snap.volume))
        for (value, item) in volumePresetItems {
            item.state = abs(snap.volume - value) < 0.025 ? .on : .off
        }

        // Conditional permission prompts
        permissionItem.isHidden = hasInputPermission()
        accessibilityItem.isHidden = hasAccessibilityPermission()

        // Launch at Login
        launchAtLoginItem.isEnabled = LaunchAtLogin.isAvailable
        launchAtLoginItem.state = LaunchAtLogin.isEnabled ? .on : .off
    }

    func menuWillOpen(_ menu: NSMenu) {
        refreshUI()
    }

    private func buildMenu() {
        // 1. Mechanical Mouse Click
        configureItem(mouseClickItem, title: "Mechanical Mouse Click", symbol: "computermouse", action: #selector(toggleMouseClick))
        menu.addItem(mouseClickItem)

        // 2. Mechanical Mouse Scroll
        configureItem(mouseScrollItem, title: "Mechanical Mouse Scroll", symbol: "scroll", action: #selector(toggleMouseScroll))
        menu.addItem(mouseScrollItem)

        // 3. Key Press Sound
        configureItem(keyPressItem, title: "Key Press Sound", symbol: "keyboard", action: #selector(toggleKeyPress))
        menu.addItem(keyPressItem)

        // 4. Spatial Audio
        configureItem(spatialAudioItem, title: "Spatial Audio", symbol: "headphones", action: #selector(toggleSpatialAudio))
        menu.addItem(spatialAudioItem)

        // 5. Randomized Pitch
        configureItem(randomizedPitchItem, title: "Randomized Pitch", symbol: "waveform.path.ecg", action: #selector(toggleRandomizedPitch))
        menu.addItem(randomizedPitchItem)

        // 6. Mouse Click Sounds >
        configureItem(mouseSoundsItem, title: "Mouse Click Sounds", symbol: "computermouse", action: nil)
        for profile in MouseSoundProfile.allCases {
            let item = NSMenuItem(title: profile.displayName, action: #selector(selectMouseProfile(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = profile.rawValue
            mouseSoundsMenu.addItem(item)
        }
        mouseSoundsItem.submenu = mouseSoundsMenu
        menu.addItem(mouseSoundsItem)

        // 7. Keyboard Sounds >
        configureItem(keyboardSoundsItem, title: "Keyboard Sounds", symbol: "keyboard", action: nil)
        for profile in KeyboardSoundProfile.allCases {
            let item = NSMenuItem(title: profile.displayName, action: #selector(selectKeyboardProfile(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = profile.rawValue
            keyboardSoundsMenu.addItem(item)
        }
        keyboardSoundsItem.submenu = keyboardSoundsMenu
        menu.addItem(keyboardSoundsItem)

        // 8. Volume Level >
        configureItem(volumeItem, title: "Volume Level", symbol: "speaker.wave.2", action: nil)
        let sliderView = VolumeSliderMenuView(initialVolume: settings.volume) { [weak self] newVolume in
            guard let self else { return }
            self.settings.volume = newVolume
            self.audioEngine.setVolume(newVolume)
            self.onSettingsChanged()
            self.refreshVolumeOnly()
        }
        self.volumeSliderView = sliderView

        let sliderItem = NSMenuItem()
        sliderItem.view = sliderView
        volumeMenu.addItem(sliderItem)
        volumeMenu.addItem(.separator())

        let presets: [(String, Float)] = [
            ("100%", 1.0),
            ("75%", 0.75),
            ("50%", 0.50),
            ("25%", 0.25),
            ("10%", 0.10),
            ("Mute", 0.0)
        ]
        for (label, value) in presets {
            let item = NSMenuItem(title: label, action: #selector(selectVolumePreset(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = NSNumber(value: value)
            volumePresetItems.append((value: value, item: item))
            volumeMenu.addItem(item)
        }
        volumeItem.submenu = volumeMenu
        menu.addItem(volumeItem)

        menu.addItem(.separator())

        // Conditional permission rows
        configureItem(permissionItem, title: "Enable Input Monitoring…", symbol: "exclamationmark.triangle.fill", action: #selector(requestPermission))
        menu.addItem(permissionItem)

        configureItem(accessibilityItem, title: "Enable Accessibility (Smart Sound)…", symbol: "accessibility", action: #selector(requestAccessibility))
        menu.addItem(accessibilityItem)

        // Utility rows
        configureItem(testSoundItem, title: "Test Sound", symbol: "play.circle", action: #selector(playTestSound))
        menu.addItem(testSoundItem)

        configureItem(launchAtLoginItem, title: "Launch at Login", symbol: "arrow.clockwise", action: #selector(toggleLaunchAtLogin))
        menu.addItem(launchAtLoginItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "Quit Keynote", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
    }

    private func configureItem(_ item: NSMenuItem, title: String, symbol: String, action: Selector?) {
        item.title = title
        item.image = symbolImage(symbol)
        item.target = action == nil ? nil : self
        item.action = action
    }

    private func symbolImage(_ name: String) -> NSImage? {
        let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)
        let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .regular)
        let configured = image?.withSymbolConfiguration(config)
        configured?.isTemplate = true
        return configured
    }

    private func volumeSymbolName(for volume: Float) -> String {
        if volume <= 0.001 { return "speaker.slash" }
        if volume < 0.34 { return "speaker.wave.1" }
        if volume < 0.67 { return "speaker.wave.2" }
        return "speaker.wave.3"
    }

    private func refreshVolumeOnly() {
        let vol = settings.volume
        volumeItem.image = symbolImage(volumeSymbolName(for: vol))
        for (value, item) in volumePresetItems {
            item.state = abs(vol - value) < 0.025 ? .on : .off
        }
        if let button = statusItem.button {
            let active = settings.anySoundEnabled && vol > 0.001
            button.image = KeynoteLogo.statusBarImage(isActive: active)
            button.toolTip = active ? "Keynote — Active" : "Keynote — Paused"
        }
    }

    @objc private func toggleMouseClick() {
        settings.mouseClickEnabled.toggle()
        onSettingsChanged()
        refreshUI()
    }

    @objc private func toggleMouseScroll() {
        settings.mouseScrollEnabled.toggle()
        onSettingsChanged()
        refreshUI()
    }

    @objc private func toggleKeyPress() {
        settings.keyPressEnabled.toggle()
        onSettingsChanged()
        refreshUI()
    }

    @objc private func toggleSpatialAudio() {
        settings.spatialAudioEnabled.toggle()
        onSettingsChanged()
        refreshUI()
    }

    @objc private func toggleRandomizedPitch() {
        settings.randomizedPitchEnabled.toggle()
        onSettingsChanged()
        refreshUI()
    }

    @objc private func selectMouseProfile(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let profile = MouseSoundProfile(rawValue: raw) else { return }
        settings.mouseSoundProfile = profile
        onSettingsChanged()
        refreshUI()

        audioEngine.start()
        let snap = settings.snapshot
        audioEngine.playMouseClick(isDown: true, pan: 0.0, settings: snap)
        DispatchQueue.global(qos: .userInteractive).asyncAfter(deadline: .now() + 0.065) { [weak self] in
            self?.audioEngine.playMouseClick(isDown: false, pan: 0.0, settings: snap)
        }
    }

    @objc private func selectKeyboardProfile(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let profile = KeyboardSoundProfile(rawValue: raw) else { return }
        settings.keyboardSoundProfile = profile
        onSettingsChanged()
        refreshUI()

        audioEngine.start()
        let snap = settings.snapshot
        audioEngine.playKey(keyCode: 36, isDown: true, settings: snap)
        DispatchQueue.global(qos: .userInteractive).asyncAfter(deadline: .now() + 0.06) { [weak self] in
            self?.audioEngine.playKey(keyCode: 36, isDown: false, settings: snap)
        }
    }

    @objc private func selectVolumePreset(_ sender: NSMenuItem) {
        guard let number = sender.representedObject as? NSNumber else { return }
        let newVolume = number.floatValue
        settings.volume = newVolume
        audioEngine.setVolume(newVolume)
        onSettingsChanged()
        refreshUI()
        if newVolume > 0.001 {
            audioEngine.start()
            audioEngine.playKey(keyCode: 0, isDown: true, settings: settings.snapshot)
        }
    }

    @objc private func requestPermission() {
        onRequestPermission()
    }

    @objc private func requestAccessibility() {
        onRequestAccessibility()
    }

    @objc private func playTestSound() {
        audioEngine.playPreviewSequence(settings: settings.snapshot)
    }

    @objc private func toggleLaunchAtLogin() {
        LaunchAtLogin.toggle()
        refreshUI()
    }

    @objc private func quitApp() {
        NSApplication.shared.terminate(nil)
    }
}

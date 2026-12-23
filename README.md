# Keynote

A lightweight, ultra-low-latency native macOS menu bar app that brings realistic mechanical keyboard, mouse click, and scroll wheel sounds to your Mac.

Built in **Swift 6** with **zero third-party dependencies** — powered by a pre-rendered multi-stage physical-modeling acoustic synthesizer and a lock-free real-time audio mixer.

---

## Features

- **Mechanical Key Press Sound**: Authentic downstroke and upstroke acoustics with distinct tuning per key category (alpha keys, spacebar with stabilizer tick, Return, Backspace, and modifiers) and auto-repeat suppression.
- **Mechanical Mouse Click**: Snappy microswitch down & up release clicks.
- **Mechanical Mouse Scroll**: Tactile encoder detents for both continuous trackpads/Magic Mouse and discrete notched scroll wheels, with rubber-band bounce filtering.
- **Spatial Audio**: Equal-power stereo panning mapped to physical left-to-right keyboard key positions and cursor screen X position.
- **Randomized Pitch**: Subtle ±5.5% pitch and ±8% gain micro-variation per stroke for organic realism.
- **12 Keyboard Sound Profiles**:
  - **Classic Mechanical (MX Red)** *(default)*
  - **Creamy PE-Foam (Marbly)**
  - **Boba U4T (Tactile Thock)**
  - **Holy Panda (Poppy Clack)**
  - **Gateron Ink Black (Deep Muted)**
  - **Cherry MX Blue (Clicky)**
  - **Kailh Box Jade (Heavy Clickbar)**
  - **Topre Electrostatic (Rubbery Thock)**
  - **Cherry MX Brown (Light Office)**
  - **IBM Model M (Buckling Spring)**
  - **Vintage Typewriter** *(includes brass carriage bell on Return)*
  - **MacBook Scissor (Flat Laptop)**
- **7 Mouse Click Sound Profiles**:
  - **Razer Optical (Snappy)** *(default)*
  - **Omron Crisp (Gaming)**
  - **Kailh GM 8.0 (Crisp Heavy)**
  - **Huano Pink Dot (Rounded)**
  - **Magic Mouse (Glass Click)**
  - **Silent Tactile (Muted)**
  - **Retro Mechanical (Vintage)**
- **Live Volume Control**: Continuous slider plus quick presets (`100%`, `75%`, `50%`, `25%` default, `10%`, `Mute`).
- **Native macOS Integration**: Custom monochrome Retina menu bar logo, Launch at Login (`SMAppService`), automatic sleep/wake and headphone route-change recovery, and zero Dock icon (`LSUIElement`).
- **Privacy-First**: Uses a `.listenOnly` event tap purely to trigger local audio. No keystrokes or mouse data are ever logged, stored, or sent over the network.

---

## Requirements

- **macOS 15.0 (Sequoia)** or later
- **Xcode 16+** or **Swift 6.0+** toolchain (to build from source)

---

## Installation

### Build & Run from Source

```bash
git clone https://github.com/sadewole/keynote-mac.git
cd keynote-mac
make run
```

This compiles the release binary, packages `build/Keynote.app`, ad-hoc signs it, and launches it in your menu bar.

To install permanently in your Applications folder:

```bash
make app
cp -R build/Keynote.app /Applications/Keynote.app
open /Applications/Keynote.app
```

### Granting Required Permissions (First Launch)

Because Keynote listens for global keyboard and mouse events across all apps, macOS requires **Input Monitoring** permission:

1. Launch **Keynote** and click its keycap logo in the macOS menu bar.
2. Click **Enable Input Monitoring…** (or open **System Settings → Privacy & Security → Input Monitoring**).
3. Enable the toggle next to **Keynote**. Keynote polls automatically and starts playing sounds as soon as access is granted.
4. *(Optional)* Click **Enable Accessibility (Smart Sound)…** and enable **Keynote** under **System Settings → Privacy & Security → Accessibility** to enable context-aware sound behavior.

> Tip: You can click **Test Sound** in the Keynote menu at any time to preview profiles and volume even before granting Input Monitoring.

---

## Troubleshooting: Sound Not Working

If typing, clicking, or scrolling does not produce sound, run through these checks:

### 1. Rebuilt the app and sound stopped working? (Ad-hoc code signing / TCC)
When building locally with ad-hoc signing (`codesign --sign -`), macOS binds Input Monitoring and Accessibility permissions to the **previous binary's code hash**. After a rebuild, System Settings may still show Keynote checked even though macOS is silently blocking events.

**Fix:**
1. Quit Keynote (`Quit Keynote` in the menu bar or `killall Keynote`).
2. Reset its permission entry in Terminal:
   ```bash
   tccutil reset ListenEvent com.keynote.mechanicalsound
   tccutil reset Accessibility com.keynote.mechanicalsound
   ```
   *(Or manually open **System Settings → Privacy & Security → Input Monitoring**, select **Keynote**, click **`-`** to remove it, and re-add `Keynote.app`.)*
3. Relaunch `open build/Keynote.app` and re-enable the permission when prompted.

> **Developer tip:** If you rebuild frequently, create a local self-signed **Code Signing** certificate in **Keychain Access** and sign with `codesign --force --deep --sign "Your Cert Name" build/Keynote.app` so macOS preserves permissions across rebuilds.

### 2. Test Sound works, but real typing/clicking is silent
- Open the Keynote menu and check whether **Enable Input Monitoring…** is visible — if so, Input Monitoring is not active yet.
- Make sure **Key Press Sound**, **Mechanical Mouse Click**, and **Mechanical Mouse Scroll** are checked in the menu.
- If macOS still does not activate the tap after toggling Input Monitoring on, quit and relaunch Keynote once.

### 3. Even Test Sound is silent
- Check **Volume Level** in the Keynote menu (make sure it is not set to **Mute** / `0%`, and try raising it from the `25%` default).
- Check your Mac's system output volume and active audio output device (headphones/AirPods/speakers).

---

## Architecture

Keynote is split into a headless, testable core library (`KeynoteCore`) and a thin AppKit menu bar host (`Keynote`):

```text
Sources/
├── KeynoteCore/
│   ├── Models/
│   │   ├── SoundProfiles.swift       # Keyboard (12) & Mouse (7) profile enums + KeyCategory
│   │   └── AppSettings.swift         # Thread-safe UserDefaults-backed settings store
│   ├── Audio/
│   │   ├── SoundSynthesizer.swift    # Multi-stage physical-modeling 48kHz PCM synthesizer
│   │   ├── SoundBank.swift           # Flat pre-rendered sample bank (zero runtime allocations)
│   │   ├── LockFreeRingBuffer.swift  # Wait-free SPSC/MPSC trigger queue (Synchronization.Atomic)
│   │   └── AudioEngine.swift         # AVAudioEngine + AVAudioSourceNode 32-voice stereo mixer
│   └── Input/
│       ├── KeyboardLayoutMap.swift   # macOS keyCode -> physical stereo pan, category, modifier masks
│       ├── ScrollDetentTracker.swift # Continuous & discrete scroll accumulator + bounce filter
│       ├── AccessibilityContext.swift# Non-blocking cached AX focus & scroll-boundary inspector
│       └── InputMonitor.swift        # Dedicated .userInteractive CFRunLoop CGEventTap (.listenOnly)
└── KeynoteApp/
    ├── main.swift                    # Accessory NSApplication bootstrap
    ├── AppDelegate.swift             # Wiring, permission polling, sleep/wake recovery
    ├── StatusMenuController.swift    # Native NSMenu UI & live Volume slider
    ├── KeynoteLogo.swift             # Vector-drawn monochrome Retina menu bar icon
    └── LaunchAtLogin.swift           # SMAppService.mainApp wrapper
```

### Real-Time Performance Design
- All sound variants are synthesized once at startup (~0.1s in release) into a flat contiguous `Float` buffer.
- Global input capture runs on a dedicated `.userInteractive` thread and pushes `VoiceTrigger` structs into a lock-free ring buffer (`Synchronization.Atomic`).
- The CoreAudio `AVAudioSourceNode` render callback performs zero allocations, zero locks, and zero ARC traffic, mixing up to 32 polyphonic voices with linear fractional pitch interpolation, equal-power panning, and soft-clipping above `0.85`.

---

## Testing

Run the full unit test suite:

```bash
make test
# or
swift test
```

Test coverage in `Tests/KeynoteCoreTests/`:
- **`SoundSynthesizerTests`**: Verifies all 12 keyboard profiles × 5 key categories (down & up), all 7 mouse profiles (down & up), scroll ticks, and non-text-field sounds are finite, non-silent, bounded (`<= 1.0`), spectrally distinct, and fast to generate.
- **`AudioMixerTests`**: Exercises offline stereo rendering — equal-power stereo panning, pitch-rate time scaling, mute/volume scaling, 32+ voice stealing, and soft-clipping bounds.
- **`LockFreeRingBufferTests`**: Verifies FIFO ordering, full-buffer handling, and wrap-around across cycles.
- **`KeyboardLayoutMapTests`**: Verifies left-to-right spatial pan ordering, key category classification, and hardware modifier masks.
- **`ScrollDetentTrackerTests`**: Verifies continuous scroll threshold accumulation, refractory limiting, direction reversal reset, discrete wheel ticks, and momentum-end/bounce suppression.
- **`AccessibilityContextTests`**: Verifies text-input role/terminal/fail-open classification, printable key filtering, and scroll boundary checks.
- **`AppSettingsTests`**: Verifies defaults (`Classic Mechanical (MX Red)`, `Razer Optical (Snappy)`, `25%` volume), clamping, and `UserDefaults` persistence.

---

## Contributing

Contributions are welcome! Whether you want to tune existing acoustic profiles, add new mechanical switch or mouse sounds, improve macOS ergonomics, or add test cases, please read [CONTRIBUTING.md](CONTRIBUTING.md) first.

---

## License

MIT License — see [LICENSE](LICENSE) for details.

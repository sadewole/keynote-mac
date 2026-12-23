<p align="center">
  <img src="Resources/AppIcon.png" width="128" height="128" alt="Keynote App Icon" />
</p>

<h1 align="center">Keynote</h1>

<p align="center">
  <strong>Tactile mechanical keyboard, mouse click, and scroll wheel acoustics for macOS.</strong><br />
  Native Swift 6 menu bar app &middot; Physical-modeling audio synthesis &middot; Zero external dependencies
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-15.0%2B-000000?style=flat-square&logo=apple" alt="macOS 15.0+" />
  <img src="https://img.shields.io/badge/Swift-6.0-F05138?style=flat-square&logo=swift&logoColor=white" alt="Swift 6.0" />
  <img src="https://img.shields.io/badge/Dependencies-0-2ea44f?style=flat-square" alt="Zero Dependencies" />
  <img src="https://img.shields.io/badge/License-MIT-blue?style=flat-square" alt="MIT License" />
</p>

---

Keynote brings responsive, realistic mechanical switch and mouse microswitch sound effects to any Mac. Rather than shipping bulky audio packs or running a web runtime in the background, Keynote synthesizes all switch acoustics once at startup into a flat memory bank and mixes them on CoreAudio's real-time thread with zero allocations.

## Features

- **Full Keystroke Acoustics** — Separate downstroke and upstroke synthesis with key-category physics (alpha keys, stabilized spacebar, Enter, Backspace, and modifiers) and automatic key-repeat suppression.
- **Mouse Click & Scroll Wheel** — Snappy microswitch press/release sounds plus mechanical encoder scroll detents tuned for both trackpads and notched scroll wheels, with rubber-band bounce filtering.
- **Spatial Audio** — Equal-power stereo panning mapped to physical left-to-right keyboard geometry and cursor screen position.
- **Randomized Pitch** — Subtle per-stroke pitch and velocity micro-variation so rapid typing sounds organic.
- **Lightweight & Private** — Lives quietly in your menu bar (`LSUIElement`), pauses the audio engine when idle/disabled, recovers automatically from sleep and headphone switches, and uses a `.listenOnly` event tap. No keystrokes or input data are ever recorded or transmitted.

## Sound Library

### Keyboard Profiles (12)

| Profile | Character |
| :--- | :--- |
| **Classic Mechanical (MX Red)** *(Default)* | Dry, bright, snappy ABS mechanical clack |
| **Creamy PE-Foam (Marbly)** | Hollow, poppy custom PE-foam & tape-mod resonance |
| **Boba U4T (Tactile Thock)** | Distinct tactile bump into a heavy PBT bottom-out |
| **Holy Panda (Poppy Clack)** | Bright, energetic polycarbonate plate tactile snap |
| **Gateron Ink Black (Deep Muted)** | Dark, heavy, low-passed lubed linear thump |
| **Cherry MX Blue (Clicky)** | Razor-sharp high-pitched click-jacket double snap |
| **Kailh Box Jade (Heavy Clickbar)** | Chunky, deeper metallic click-bar snap |
| **Topre Electrostatic (Rubbery Thock)** | Cushioned, velvety rubber-dome thock |
| **Cherry MX Brown (Light Office)** | Crisp, understated everyday tactile |
| **IBM Model M (Buckling Spring)** | Heavy vintage snap with metallic spring ring |
| **Vintage Typewriter** | Steel striker impact with brass carriage bell on Return |
| **MacBook Scissor (Flat Laptop)** | Ultra-short, dry low-profile laptop tap |

### Mouse Click Profiles (7)

| Profile | Character |
| :--- | :--- |
| **Razer Optical (Snappy)** *(Default)* | Dry, hollow, ultra-fast optical snap |
| **Omron Crisp (Gaming)** | Classic sharp gaming microswitch |
| **Kailh GM 8.0 (Crisp Heavy)** | Punchy, slightly deeper tactile click |
| **Huano Pink Dot (Rounded)** | Tight, rounded enthusiast microswitch |
| **Magic Mouse (Glass Click)** | Clean, glossy low-profile shell click |
| **Silent Tactile (Muted)** | Soft, dampened low-frequency click |
| **Retro Mechanical (Vintage)** | Hollow vintage ABS microswitch |

## Installation

### Requirements
- **macOS 15.0 (Sequoia)** or later
- **Xcode 16+** or **Swift 6.0+** toolchain

### Build & Run from Source

```bash
git clone https://github.com/sadewole/keynote-mac.git
cd keynote-mac
make run
```

To install permanently in `/Applications`:

```bash
make app
cp -R build/Keynote.app /Applications/Keynote.app
open /Applications/Keynote.app
```

### First-Launch Permissions

Global sound playback requires macOS **Input Monitoring** access:

1. Click the **Keynote** keycap icon in the menu bar.
2. Select **Enable Input Monitoring…** (or open **System Settings → Privacy & Security → Input Monitoring**) and enable **Keynote**.
3. *(Optional)* Select **Enable Accessibility (Smart Sound)…** and enable **Keynote** under **Privacy & Security → Accessibility** for context-aware sound behavior.

You can click **Test Sound** in the menu at any time to preview profiles and adjust volume before granting permissions.

## Troubleshooting

<details>
<summary><strong>Sound stopped working after rebuilding the app</strong></summary>

Local builds are ad-hoc signed (`codesign --sign -`), which generates a new code signature hash on each build. macOS may still show **Keynote** toggled on in System Settings while silently blocking events for the new binary.

1. Quit Keynote (`Quit Keynote` in the menu bar or `killall Keynote`).
2. Reset its TCC permission entries:
   ```bash
   tccutil reset ListenEvent com.keynote.mechanicalsound
   tccutil reset Accessibility com.keynote.mechanicalsound
   ```
   *(Alternatively, remove Keynote with `-` in **System Settings → Privacy & Security → Input Monitoring** and re-add `Keynote.app`.)*
3. Relaunch `open build/Keynote.app` and grant permission when prompted.

*Tip: To preserve permissions across local rebuilds, create a self-signed **Code Signing** certificate in Keychain Access and sign `build/Keynote.app` with that identity instead of `-`.*

</details>

<details>
<summary><strong>Test Sound works, but typing or clicking is silent</strong></summary>

- Open the Keynote menu and confirm **Enable Input Monitoring…** is no longer shown.
- Verify **Key Press Sound**, **Mechanical Mouse Click**, and **Mechanical Mouse Scroll** are checked.
- If you just toggled Input Monitoring on, quit and relaunch Keynote once so macOS attaches the event tap.

</details>

<details>
<summary><strong>No sound at all (including Test Sound)</strong></summary>

- Check **Volume Level** in the Keynote menu (default is `25%`) and ensure it is not set to **Mute**.
- Confirm your Mac's system output volume is up and routed to the expected audio device.

</details>

## Architecture

Keynote is structured as a testable core library (`KeynoteCore`) and a minimal AppKit menu bar executable (`Keynote`):

- **Synthesis (`SoundSynthesizer`, `SoundBank`)** — Multi-stage 48 kHz physical modeling (pre-travel click/tactile transient, 3 keycap cavity modal resonances, body thock, warm saturation, and early desk reflections) pre-rendered once at startup into contiguous `Float` buffers.
- **Real-Time Mixer (`AudioEngine`, `LockFreeRingBuffer`)** — `AVAudioEngine` + `AVAudioSourceNode` pulling `VoiceTrigger` structs from a wait-free `Synchronization.Atomic` ring buffer into a fixed 32-voice stereo pool with fractional linear pitch interpolation, equal-power panning, and soft-clipping above `0.85`.
- **Input Pipeline (`InputMonitor`, `KeyboardLayoutMap`, `ScrollDetentTracker`, `AccessibilityContext`)** — Dedicated `.userInteractive` `CFRunLoop` running a `.listenOnly` `CGEventTap` with automatic tap-timeout recovery and non-blocking cached Accessibility queries.

## Testing

```bash
make test
```

The test suite (`Tests/KeynoteCoreTests/`) covers:

| Suite | Coverage |
| :--- | :--- |
| `SoundSynthesizerTests` | Finite, bounded, non-silent buffers across all 12 keyboard & 7 mouse profiles, spectral separation, and startup generation speed |
| `AudioMixerTests` | Offline stereo rendering, equal-power panning, pitch-rate scaling, mute/volume handling, 32-voice stealing, and soft-clipping |
| `LockFreeRingBufferTests` | FIFO ordering, capacity saturation, and multi-cycle wrap-around |
| `KeyboardLayoutMapTests` | Physical left-to-right stereo pan ordering, key categories, and modifier masks |
| `ScrollDetentTrackerTests` | Continuous threshold accumulation, refractory limiting, direction reversal, discrete wheel steps, and momentum bounce filtering |
| `AccessibilityContextTests` | Text-input & terminal classification, fail-open container handling, printable key filtering, and scroll bounds |
| `AppSettingsTests` | Default values (`Classic Mechanical`, `Razer Optical`, `25%` volume), clamping, and `UserDefaults` persistence |

## Contributing

Contributions are welcome — from tuning switch acoustics and adding new profiles to improving macOS integration and test coverage. See [CONTRIBUTING.md](CONTRIBUTING.md) for development commands, real-time audio guidelines, and PR conventions.

## License

Released under the [MIT License](LICENSE).

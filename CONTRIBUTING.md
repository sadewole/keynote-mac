# Contributing to Keynote

Thank you for your interest in contributing to **Keynote**!

## Development Setup

### Prerequisites
- macOS 15.0+
- Xcode 16+ / Swift 6.0+

### Common Commands

```bash
# Run all unit tests
make test

# Build debug binary
make build

# Build and package signed build/Keynote.app
make app

# Build and launch Keynote.app
make run

# Remove .build and build artifacts
make clean
```

## Project Guidelines

- **Zero external dependencies**: Keep `Package.swift` free of third-party packages so builds remain fast, self-contained, and offline-friendly.
- **Swift 6 strict concurrency**: All code must compile cleanly under Swift 6 language mode with zero concurrency warnings or errors.
- **Real-time audio safety**: Never allocate memory, acquire blocking locks, perform I/O, or invoke Objective-C/ARC messaging inside `AudioMixerState.render(...)`.
- **Non-blocking input tap**: Never perform synchronous IPC (such as `AXUIElement` calls) on the `CGEventTap` thread — offload to a background queue and read cached snapshots lock-fast.
- **Test coverage**: Add or update XCTest cases in `Tests/KeynoteCoreTests/` for any new DSP logic, sound profile, input handling, or settings change.

## Adding a New Sound Profile

1. Add the enum case and `displayName` in `Sources/KeynoteCore/Models/SoundProfiles.swift`.
2. Add its acoustic recipe in `Sources/KeynoteCore/Audio/SoundSynthesizer.swift` — make sure its attack, frequency spectrum, and decay are clearly distinct from existing profiles.
3. Map its index in `Sources/KeynoteCore/Audio/SoundBank.swift`.
4. Run `make test` to verify finite, non-clipping, non-silent buffers and sound bank generation speed.
5. Run `make run` and test the profile by ear across alpha keys, spacebar, Enter, and fast typing.

## Submitting a Pull Request

1. Fork the repository and create a feature or fix branch from `main` (e.g. `feat/alps-switch-profile` or `fix/scroll-wheel-inertia`).
2. Keep commits focused and use conventional commit prefixes (`feat:`, `fix:`, `docs:`, `test:`, `refactor:`).
3. Ensure `swift test` and `make app` pass cleanly before opening your PR.
4. Include a clear description of what changed and how you verified it on macOS.

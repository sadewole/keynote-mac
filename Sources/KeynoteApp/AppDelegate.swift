import AppKit
import KeynoteCore
import os

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private struct FrontmostApp: Sendable {
        var bundleID: String?
        var pid: pid_t?
    }

    private let settings = AppSettings()
    private lazy var audioEngine = AudioEngine(initialVolume: settings.volume)
    private let frontmostAppLock = OSAllocatedUnfairLock<FrontmostApp>(initialState: FrontmostApp())
    private lazy var accessibilityContext = AccessibilityContext { [weak self] in
        guard let self else { return (nil, nil) }
        return self.frontmostAppLock.withLock { ($0.bundleID, $0.pid) }
    }
    private var inputMonitor: InputMonitor?
    private var menuController: StatusMenuController?
    private var permissionTimer: Timer?
    private var wakeObserver: NSObjectProtocol?
    private var appActivateObserver: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let initialApp = NSWorkspace.shared.frontmostApplication
        frontmostAppLock.withLock {
            $0 = FrontmostApp(bundleID: initialApp?.bundleIdentifier, pid: initialApp?.processIdentifier)
        }

        let engine = self.audioEngine
        let appSettings = self.settings
        let axContext = self.accessibilityContext

        let monitor = InputMonitor { event in
            let snap = appSettings.snapshot
            switch event {
            case .key(let keyCode, let isDown, let hasCommandOrControl):
                guard snap.keyPressEnabled else { return }
                let useTextInputSound: Bool
                if !hasCommandOrControl && KeyboardLayoutMap.isPrintableTypingKey(keyCode) {
                    useTextInputSound = axContext.isFocusedInTextInput
                } else {
                    useTextInputSound = true
                }
                engine.playKey(
                    keyCode: keyCode,
                    isDown: isDown,
                    isTextInput: useTextInputSound,
                    settings: snap
                )

                // Keep focus cache fresh after navigation keys or idle gaps without blocking the tap.
                if !isDown && (keyCode == 48 || keyCode == 36 || keyCode == 53) {
                    axContext.scheduleFocusRefresh(delay: 0.03)
                } else if isDown {
                    axContext.scheduleFocusRefreshIfStale(maxAge: 0.08)
                }

            case .mouseClick(let isDown, let pan):
                if isDown {
                    axContext.scheduleFocusRefresh(delay: 0.015)
                } else {
                    // Clicking often moves focus into/out of text fields; refresh shortly after release.
                    axContext.scheduleFocusRefresh(delay: 0.035)
                }
                guard snap.mouseClickEnabled else { return }
                engine.playMouseClick(isDown: isDown, pan: pan, settings: snap)

            case .mouseScroll(let detent, let pan, let location, let isHorizontal):
                guard snap.mouseScrollEnabled else { return }
                if !isHorizontal {
                    axContext.scheduleScrollRefresh(at: location)
                    guard axContext.canScroll(direction: detent.direction, at: location) else { return }
                }
                engine.playMouseScroll(detent: detent, pan: pan, settings: snap)
            }
        }
        self.inputMonitor = monitor

        self.menuController = StatusMenuController(
            settings: appSettings,
            audioEngine: engine,
            hasInputPermission: { [weak monitor] in
                monitor?.isRunning ?? false
            },
            hasAccessibilityPermission: {
                AccessibilityContext.isTrusted()
            },
            onRequestPermission: { [weak self] in
                self?.requestInputMonitoringPermission()
            },
            onRequestAccessibility: { [weak self] in
                self?.requestAccessibilityPermission()
            },
            onSettingsChanged: { [weak self] in
                self?.syncEngineState()
            }
        )

        syncEngineState()
        accessibilityContext.scheduleFocusRefresh()
        startInputMonitorOrPoll()

        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.handleSystemWake()
            }
        }

        appActivateObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let info = FrontmostApp(bundleID: app?.bundleIdentifier, pid: app?.processIdentifier)
            Task { @MainActor in
                guard let self else { return }
                self.frontmostAppLock.withLock { $0 = info }
                self.accessibilityContext.scheduleFocusRefresh(delay: 0.04)
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        permissionTimer?.invalidate()
        permissionTimer = nil
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
        }
        if let appActivateObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(appActivateObserver)
        }
        inputMonitor?.stop()
        audioEngine.stop()
    }

    private func syncEngineState() {
        audioEngine.setVolume(settings.volume)
        if settings.anySoundEnabled {
            audioEngine.start()
        } else {
            audioEngine.stop()
        }
    }

    private func startInputMonitorOrPoll() {
        guard let monitor = inputMonitor else { return }
        if monitor.start() {
            menuController?.refreshUI()
        }

        let needsInput = !monitor.isRunning
        let needsAX = !AccessibilityContext.isTrusted()
        if !needsInput && !needsAX {
            permissionTimer?.invalidate()
            permissionTimer = nil
            return
        }

        // Poll gently until Input Monitoring and Accessibility permissions are active.
        guard permissionTimer == nil else { return }
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, let monitor = self.inputMonitor else { return }
                if !monitor.isRunning && (InputMonitor.hasInputMonitoringPermission() || monitor.start()) {
                    if !monitor.isRunning {
                        _ = monitor.start()
                    }
                    self.menuController?.refreshUI()
                }
                let axNow = AccessibilityContext.isTrusted()
                if axNow {
                    self.accessibilityContext.scheduleFocusRefresh()
                }
                if monitor.isRunning && axNow {
                    self.permissionTimer?.invalidate()
                    self.permissionTimer = nil
                    self.menuController?.refreshUI()
                }
            }
        }
    }

    private func requestInputMonitoringPermission() {
        _ = InputMonitor.requestInputMonitoringPermission()
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent") {
            NSWorkspace.shared.open(url)
        }
        startInputMonitorOrPoll()
    }

    private func requestAccessibilityPermission() {
        _ = AccessibilityContext.requestPermission()
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
        startInputMonitorOrPoll()
    }

    private func handleSystemWake() {
        syncEngineState()
        accessibilityContext.scheduleFocusRefresh()
        if let monitor = inputMonitor, !monitor.isRunning {
            startInputMonitorOrPoll()
        }
    }
}

import AppKit
import KeynoteCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let settings = AppSettings()
    private lazy var audioEngine = AudioEngine(initialVolume: settings.volume)
    private var inputMonitor: InputMonitor?
    private var menuController: StatusMenuController?
    private var permissionTimer: Timer?
    private var wakeObserver: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let engine = self.audioEngine
        let appSettings = self.settings

        let monitor = InputMonitor { event in
            let snap = appSettings.snapshot
            switch event {
            case .key(let keyCode, let isDown):
                guard snap.keyPressEnabled else { return }
                engine.playKey(keyCode: keyCode, isDown: isDown, settings: snap)

            case .mouseClick(let isDown, let pan):
                guard snap.mouseClickEnabled else { return }
                engine.playMouseClick(isDown: isDown, pan: pan, settings: snap)

            case .mouseScroll(let detent, let pan):
                guard snap.mouseScrollEnabled else { return }
                engine.playMouseScroll(detent: detent, pan: pan, settings: snap)
            }
        }
        self.inputMonitor = monitor

        self.menuController = StatusMenuController(
            settings: appSettings,
            audioEngine: engine,
            hasInputPermission: { [weak monitor] in
                (monitor?.isRunning ?? false) || InputMonitor.hasInputMonitoringPermission()
            },
            onRequestPermission: { [weak self] in
                self?.requestInputMonitoringPermission()
            },
            onSettingsChanged: { [weak self] in
                self?.syncEngineState()
            }
        )

        syncEngineState()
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
    }

    func applicationWillTerminate(_ notification: Notification) {
        permissionTimer?.invalidate()
        permissionTimer = nil
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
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
            permissionTimer?.invalidate()
            permissionTimer = nil
            menuController?.refreshUI()
            return
        }

        // Poll gently until the user enables Input Monitoring in System Settings.
        guard permissionTimer == nil else { return }
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, let monitor = self.inputMonitor else { return }
                if InputMonitor.hasInputMonitoringPermission() || monitor.start() {
                    if !monitor.isRunning {
                        _ = monitor.start()
                    }
                    if monitor.isRunning {
                        self.permissionTimer?.invalidate()
                        self.permissionTimer = nil
                        self.menuController?.refreshUI()
                    }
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

    private func handleSystemWake() {
        syncEngineState()
        if let monitor = inputMonitor, !monitor.isRunning {
            startInputMonitorOrPoll()
        }
    }
}

import CoreGraphics
import Foundation
import os

public enum InputEvent: Sendable {
    case key(keyCode: UInt16, isDown: Bool, hasCommandOrControl: Bool)
    case mouseClick(isDown: Bool, pan: Float)
    case mouseScroll(detent: ScrollDetent, pan: Float, location: CGPoint, isHorizontal: Bool)
}

/// Global, listen-only `CGEventTap` monitor running on a dedicated `.userInteractive` thread
/// with its own `CFRunLoop` so input-to-audio latency remains ultra-low even while menus are open.
public final class InputMonitor: @unchecked Sendable {
    public typealias EventHandler = @Sendable (InputEvent) -> Void

    private let onEvent: EventHandler
    private let stateLock = OSAllocatedUnfairLock<State>(initialState: State())
    private let monitorLock = NSLock()
    private var runtimeThread: Thread?
    private var runtimeRunLoop: CFRunLoop?
    private var runtimeEventTap: CFMachPort?

    private struct State: Sendable {
        var isRunning = false
        var activeModifierFlags: UInt64 = 0
        var scrollTracker = ScrollDetentTracker()
    }

    public init(onEvent: @escaping EventHandler) {
        self.onEvent = onEvent
    }

    deinit {
        stop()
    }

    public static func hasInputMonitoringPermission() -> Bool {
        CGPreflightListenEventAccess()
    }

    @discardableResult
    public static func requestInputMonitoringPermission() -> Bool {
        CGRequestListenEventAccess()
    }

    public var isRunning: Bool {
        stateLock.withLock { $0.isRunning }
    }

    /// Starts the global event tap. Returns `true` if the tap was created and started successfully.
    @discardableResult
    public func start() -> Bool {
        monitorLock.lock()
        let alreadyRunning = runtimeEventTap != nil
        monitorLock.unlock()
        if alreadyRunning {
            return true
        }

        let mask = Self.eventMask()
        let refcon = Unmanaged.passUnretained(self).toOpaque()

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: mask,
            callback: Self.eventTapCallback,
            userInfo: refcon
        ) else {
            return false
        }

        let ready = DispatchSemaphore(value: 0)
        let tapBox = SendableBox(tap)

        let thread = Thread { [weak self] in
            guard let self else {
                ready.signal()
                return
            }
            let localTap = tapBox.value
            let loop = CFRunLoopGetCurrent()
            let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, localTap, 0)
            CFRunLoopAddSource(loop, source, .commonModes)
            CGEvent.tapEnable(tap: localTap, enable: true)

            self.monitorLock.lock()
            self.runtimeRunLoop = loop
            self.runtimeEventTap = localTap
            self.monitorLock.unlock()

            self.stateLock.withLock { state in
                state.isRunning = true
                state.activeModifierFlags = CGEventSource.flagsState(.combinedSessionState).rawValue
                state.scrollTracker.reset()
            }

            ready.signal()
            CFRunLoopRun()

            CGEvent.tapEnable(tap: localTap, enable: false)
            CFMachPortInvalidate(localTap)

            self.monitorLock.lock()
            self.runtimeRunLoop = nil
            self.runtimeEventTap = nil
            self.runtimeThread = nil
            self.monitorLock.unlock()

            self.stateLock.withLock { state in
                state.isRunning = false
            }
        }

        thread.name = "com.keynote.input-monitor"
        thread.qualityOfService = .userInteractive
        monitorLock.lock()
        runtimeThread = thread
        monitorLock.unlock()
        thread.start()

        _ = ready.wait(timeout: .now() + 1.0)
        return isRunning
    }

    public func stop() {
        monitorLock.lock()
        let loop = runtimeRunLoop
        let tap = runtimeEventTap
        monitorLock.unlock()
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        if let loop {
            CFRunLoopStop(loop)
        }
    }

    private func handleEvent(type: CGEventType, event: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            monitorLock.lock()
            let tap = runtimeEventTap
            monitorLock.unlock()
            if let tap {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            return
        }

        switch type {
        case .keyDown:
            if event.getIntegerValueField(.keyboardEventAutorepeat) != 0 {
                return
            }
            let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
            let hasShortcutMod = event.flags.contains(.maskCommand) || event.flags.contains(.maskControl)
            onEvent(.key(keyCode: keyCode, isDown: true, hasCommandOrControl: hasShortcutMod))

        case .keyUp:
            if event.getIntegerValueField(.keyboardEventAutorepeat) != 0 {
                return
            }
            let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
            let hasShortcutMod = event.flags.contains(.maskCommand) || event.flags.contains(.maskControl)
            onEvent(.key(keyCode: keyCode, isDown: false, hasCommandOrControl: hasShortcutMod))

        case .flagsChanged:
            let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
            let rawFlags = event.flags.rawValue

            // Caps Lock toggles state on press rather than holding down.
            if keyCode == 57 {
                stateLock.withLock { $0.activeModifierFlags = rawFlags }
                onEvent(.key(keyCode: keyCode, isDown: true, hasCommandOrControl: false))
                return
            }

            guard let mask = KeyboardLayoutMap.modifierMask(forKeyCode: keyCode) else {
                stateLock.withLock { $0.activeModifierFlags = rawFlags }
                return
            }

            let transition: Bool? = stateLock.withLock { state in
                let wasDown = (state.activeModifierFlags & mask) != 0
                let isDown = (rawFlags & mask) != 0
                state.activeModifierFlags = rawFlags
                if wasDown == isDown { return nil }
                return isDown
            }

            if let isDown = transition {
                onEvent(.key(keyCode: keyCode, isDown: isDown, hasCommandOrControl: false))
            }

        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            let pan = Self.cursorPan(for: event.location)
            onEvent(.mouseClick(isDown: true, pan: pan))

        case .leftMouseUp, .rightMouseUp, .otherMouseUp:
            let pan = Self.cursorPan(for: event.location)
            onEvent(.mouseClick(isDown: false, pan: pan))

        case .scrollWheel:
            let isContinuous = event.getIntegerValueField(.scrollWheelEventIsContinuous) != 0
            let rawDelta: Double
            let isHorizontal: Bool
            if isContinuous {
                let vertical = event.getDoubleValueField(.scrollWheelEventPointDeltaAxis1)
                let horizontal = event.getDoubleValueField(.scrollWheelEventPointDeltaAxis2)
                if abs(vertical) >= abs(horizontal) {
                    rawDelta = vertical
                    isHorizontal = false
                } else {
                    rawDelta = horizontal
                    isHorizontal = true
                }
            } else {
                let vFixed = event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1)
                let vInt = Double(event.getIntegerValueField(.scrollWheelEventDeltaAxis1))
                let vertical = vFixed != 0.0 ? vFixed : vInt
                let hFixed = event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2)
                let hInt = Double(event.getIntegerValueField(.scrollWheelEventDeltaAxis2))
                let horizontal = hFixed != 0.0 ? hFixed : hInt
                if abs(vertical) >= abs(horizontal) {
                    rawDelta = vertical
                    isHorizontal = false
                } else {
                    rawDelta = horizontal
                    isHorizontal = true
                }
            }

            let momentumPhase = event.getIntegerValueField(.scrollWheelEventMomentumPhase)
            let scrollPhase = event.getIntegerValueField(.scrollWheelEventScrollPhase)
            let now = CFAbsoluteTimeGetCurrent()
            let detent = stateLock.withLock { state in
                state.scrollTracker.process(
                    delta: rawDelta,
                    isContinuous: isContinuous,
                    timestamp: now,
                    momentumPhase: momentumPhase,
                    scrollPhase: scrollPhase
                )
            }
            if let detent {
                let location = event.location
                let pan = Self.cursorPan(for: location)
                onEvent(.mouseScroll(detent: detent, pan: pan, location: location, isHorizontal: isHorizontal))
            }

        default:
            break
        }
    }

    private static func cursorPan(for point: CGPoint) -> Float {
        var displayID: CGDirectDisplayID = 0
        var displayCount: UInt32 = 0
        let err = CGGetDisplaysWithPoint(point, 1, &displayID, &displayCount)
        let bounds: CGRect
        if err == .success && displayCount > 0 {
            bounds = CGDisplayBounds(displayID)
        } else {
            bounds = CGDisplayBounds(CGMainDisplayID())
        }
        guard bounds.width > 1.0 else { return 0.0 }
        let normalized = (point.x - bounds.minX) / bounds.width // 0...1
        let pan = Float(normalized * 1.44 - 0.72) // -0.72...+0.72
        return min(max(pan, -0.72), 0.72)
    }

    private static func eventMask() -> CGEventMask {
        let types: [CGEventType] = [
            .keyDown,
            .keyUp,
            .flagsChanged,
            .leftMouseDown,
            .leftMouseUp,
            .rightMouseDown,
            .rightMouseUp,
            .otherMouseDown,
            .otherMouseUp,
            .scrollWheel
        ]
        return types.reduce(0) { mask, type in
            mask | (CGEventMask(1) << type.rawValue)
        }
    }

    private static let eventTapCallback: CGEventTapCallBack = { _, type, event, userInfo in
        guard let userInfo else {
            return Unmanaged.passUnretained(event)
        }
        let monitor = Unmanaged<InputMonitor>.fromOpaque(userInfo).takeUnretainedValue()
        monitor.handleEvent(type: type, event: event)
        return Unmanaged.passUnretained(event)
    }
}

private final class SendableBox<T>: @unchecked Sendable {
    let value: T
    init(_ value: T) { self.value = value }
}

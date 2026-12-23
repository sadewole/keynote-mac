import ApplicationServices
import CoreGraphics
import Foundation
import os

/// Pure classification helpers for Accessibility-based text-input and scroll-boundary detection.
public enum TextInputClassifier {
    private static let textInputRoles: Set<String> = [
        "AXTextField",
        "AXTextArea",
        "AXComboBox",
        "AXSearchField",
        "AXSecureTextField",
        "AXText"
    ]

    private static let textInputSubroles: Set<String> = [
        "AXSearchField",
        "AXSecureTextField",
        "AXTextField",
        "AXCodeEditor"
    ]

    /// Roles whose `AXValue` may be settable (sliders, checkboxes, etc.) that are NOT text inputs.
    private static let nonTextSettableRoles: Set<String> = [
        "AXSlider",
        "AXCheckBox",
        "AXRadioButton",
        "AXPopUpButton",
        "AXScrollBar",
        "AXSplitter",
        "AXIncrementor",
        "AXColorWell",
        "AXDisclosureTriangle",
        "AXValueIndicator",
        "AXButton",
        "AXMenuButton",
        "AXTabGroup"
    ]

    /// Terminal apps render text inside custom views rather than standard `AXTextArea` elements.
    private static let terminalBundleIDs: Set<String> = [
        "com.apple.Terminal",
        "com.googlecode.iterm2",
        "dev.warp.Warp-Stable",
        "net.kovidgoyal.kitty",
        "io.alacritty",
        "org.alacritty",
        "com.mitchellh.ghostty",
        "com.github.wez.wezterm",
        "co.zeit.hyper"
    ]

    /// Roles that are positively known to NOT accept text typing.
    /// Opaque container roles (`AXWindow`, `AXGroup`, `AXUnknown`, `AXScrollArea`) are intentionally
    /// excluded so Electron / custom editors that don't expose granular AX trees never get false non-text sounds.
    private static let explicitNonTextRoles: Set<String> = [
        "AXDesktop",
        "AXButton",
        "AXCheckBox",
        "AXRadioButton",
        "AXPopUpButton",
        "AXMenuButton",
        "AXSlider",
        "AXImage",
        "AXLink",
        "AXTabGroup",
        "AXToolbar",
        "AXMenuBar",
        "AXMenuBarItem",
        "AXMenu",
        "AXMenuItem",
        "AXList",
        "AXTable",
        "AXOutline",
        "AXBrowser",
        "AXIcon",
        "AXScrollBar",
        "AXDisclosureTriangle",
        "AXDock"
    ]

    private static let nonScrollableChromeRoles: Set<String> = [
        "AXDesktop",
        "AXMenuBar",
        "AXMenuBarItem",
        "AXMenu",
        "AXDock"
    ]

    /// Native Apple apps where `AXWindow` / `AXGroup` focus with no text field genuinely means non-text focus.
    private static let nativeNonTextWindowApps: Set<String> = [
        "com.apple.finder",
        "com.apple.systempreferences",
        "com.apple.Preview",
        "com.apple.Music",
        "com.apple.Photos"
    ]

    public static func isNonScrollableChrome(role: String?) -> Bool {
        guard let role else { return false }
        return nonScrollableChromeRoles.contains(role)
    }

    public static func isTextInput(
        role: String?,
        subrole: String?,
        isEditable: Bool?,
        isValueSettable: Bool = false,
        hasTextSelectionRange: Bool = false,
        bundleIdentifier: String?
    ) -> Bool {
        if let bundleID = bundleIdentifier, terminalBundleIDs.contains(bundleID) {
            return true
        }
        if let role, textInputRoles.contains(role) {
            return true
        }
        if let subrole, textInputSubroles.contains(subrole) {
            return true
        }
        if isEditable == true {
            return true
        }
        if hasTextSelectionRange {
            return true
        }
        if let role, explicitNonTextRoles.contains(role) {
            return false
        }
        if role == "AXWebArea" {
            // Non-editable webpage body (when an input IS focused on a webpage, role is AXTextField/AXTextArea or AXEditable == true).
            return false
        }
        if isValueSettable {
            if let role, nonTextSettableRoles.contains(role) {
                return false
            }
            return true
        }
        if let bundleID = bundleIdentifier, nativeNonTextWindowApps.contains(bundleID) {
            return false
        }
        // Fail open for opaque app containers (AXWindow / AXGroup / AXUnknown in Electron, custom editors, etc.).
        return true
    }
}

public struct ScrollBounds: Sendable, Equatable {
    public let canScrollUp: Bool
    public let canScrollDown: Bool

    public static let unknown = ScrollBounds(canScrollUp: true, canScrollDown: true)
    public static let none = ScrollBounds(canScrollUp: false, canScrollDown: false)

    public init(canScrollUp: Bool, canScrollDown: Bool) {
        self.canScrollUp = canScrollUp
        self.canScrollDown = canScrollDown
    }

    public func canScroll(direction: ScrollDetent.Direction) -> Bool {
        switch direction {
        case .up: return canScrollUp
        case .down: return canScrollDown
        }
    }

    public static func fromScrollBarValue(_ value: Double, epsilon: Double = 0.002) -> ScrollBounds {
        guard value.isFinite else { return .unknown }
        return ScrollBounds(
            canScrollUp: value > epsilon,
            canScrollDown: value < (1.0 - epsilon)
        )
    }
}

/// Non-blocking, cached Accessibility inspector for focused text-input detection
/// and scroll-boundary checks. All AX IPC runs off the event-tap thread on a serial queue
/// with a 40ms timeout so typing and scrolling latency stay unaffected.
public final class AccessibilityContext: @unchecked Sendable {
    private struct CacheState: Sendable {
        var isFocusedInTextInput: Bool = true
        var lastFocusRefresh: TimeInterval = -.infinity

        var scrollBounds: ScrollBounds = .unknown
        var scrollPoint: CGPoint = .zero
        var lastScrollRefresh: TimeInterval = -.infinity
        var lastScrollQueryDispatch: TimeInterval = -.infinity
    }

    private let cache = OSAllocatedUnfairLock<CacheState>(initialState: CacheState())
    private let axQueue = DispatchQueue(label: "com.keynote.accessibility", qos: .userInitiated)
    private let frontmostAppProvider: @Sendable () -> (bundleID: String?, pid: pid_t?)

    public init(frontmostAppProvider: @escaping @Sendable () -> (bundleID: String?, pid: pid_t?) = { (nil, nil) }) {
        self.frontmostAppProvider = frontmostAppProvider
    }

    public static func isTrusted() -> Bool {
        AXIsProcessTrusted()
    }

    @discardableResult
    public static func requestPermission() -> Bool {
        let key = "AXTrustedCheckOptionPrompt" as CFString
        let options = [key: kCFBooleanTrue!] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    /// Lock-fast read for the event tap. Defaults to `true` when Accessibility isn't granted.
    public var isFocusedInTextInput: Bool {
        guard Self.isTrusted() else { return true }
        return cache.withLock { $0.isFocusedInTextInput }
    }

    /// Lock-fast check whether the scroll area under `point` can scroll in `direction`.
    /// Defaults to `true` if Accessibility isn't granted or the cached probe is stale/far away.
    public func canScroll(direction: ScrollDetent.Direction, at point: CGPoint) -> Bool {
        guard Self.isTrusted() else { return true }
        let now = CFAbsoluteTimeGetCurrent()
        return cache.withLock { state in
            guard now - state.lastScrollRefresh <= 0.35 else {
                return true
            }
            let dx = point.x - state.scrollPoint.x
            let dy = point.y - state.scrollPoint.y
            guard (dx * dx + dy * dy) <= 2500.0 else { // within 50pt
                return true
            }
            return state.scrollBounds.canScroll(direction: direction)
        }
    }

    public func scheduleFocusRefresh(delay: TimeInterval = 0) {
        guard Self.isTrusted() else { return }
        let work: @Sendable () -> Void = { [weak self] in
            self?.performFocusQuery()
        }
        if delay > 0 {
            axQueue.asyncAfter(deadline: .now() + delay, execute: work)
        } else {
            axQueue.async(execute: work)
        }
    }

    public func scheduleFocusRefreshIfStale(maxAge: TimeInterval = 0.25) {
        guard Self.isTrusted() else { return }
        let now = CFAbsoluteTimeGetCurrent()
        let shouldRefresh = cache.withLock { state -> Bool in
            guard now - state.lastFocusRefresh >= maxAge else { return false }
            state.lastFocusRefresh = now
            return true
        }
        if shouldRefresh {
            axQueue.async { [weak self] in
                self?.performFocusQuery()
            }
        }
    }

    public func scheduleScrollRefresh(at point: CGPoint) {
        guard Self.isTrusted() else { return }
        let now = CFAbsoluteTimeGetCurrent()
        let shouldDispatch = cache.withLock { state -> Bool in
            let dx = point.x - state.scrollPoint.x
            let dy = point.y - state.scrollPoint.y
            let moved = (dx * dx + dy * dy) > 900.0 // > 30pt
            if !moved && (now - state.lastScrollQueryDispatch) < 0.075 {
                return false
            }
            state.lastScrollQueryDispatch = now
            return true
        }
        guard shouldDispatch else { return }
        axQueue.async { [weak self] in
            self?.performScrollQuery(at: point)
        }
    }

    private func performFocusQuery() {
        let appInfo = frontmostAppProvider()
        let bundleID = appInfo.bundleID

        if TextInputClassifier.isTextInput(role: nil, subrole: nil, isEditable: nil, bundleIdentifier: bundleID) {
            cache.withLock {
                $0.isFocusedInTextInput = true
                $0.lastFocusRefresh = CFAbsoluteTimeGetCurrent()
            }
            return
        }

        // Prefer querying the frontmost app directly (more reliable for Electron/custom apps),
        // falling back to system-wide focused element.
        var focusedElement: AXUIElement?
        var lastError: AXError = .failure

        if let pid = appInfo.pid, pid > 0 {
            let appEl = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(appEl, 0.04)
            var focusedObj: CFTypeRef?
            let err = AXUIElementCopyAttributeValue(appEl, kAXFocusedUIElementAttribute as CFString, &focusedObj)
            lastError = err
            if err == .success, let focusedObj, CFGetTypeID(focusedObj) == AXUIElementGetTypeID() {
                focusedElement = (focusedObj as! AXUIElement)
            }
        }

        if focusedElement == nil {
            let systemWide = AXUIElementCreateSystemWide()
            AXUIElementSetMessagingTimeout(systemWide, 0.04)
            var focusedObj: CFTypeRef?
            let err = AXUIElementCopyAttributeValue(systemWide, kAXFocusedUIElementAttribute as CFString, &focusedObj)
            lastError = err
            if err == .success, let focusedObj, CFGetTypeID(focusedObj) == AXUIElementGetTypeID() {
                focusedElement = (focusedObj as! AXUIElement)
            }
        }

        guard let element = focusedElement else {
            // Only treat missing focus as non-text-input in known native desktop/file apps (e.g. Finder);
            // fail open (`true`) for apps that don't expose Accessibility focus attributes.
            let isNativeNonText = bundleID.map { $0 == "com.apple.finder" } ?? false
            let isText = (lastError == .noValue && isNativeNonText) ? false : true
            cache.withLock {
                $0.isFocusedInTextInput = isText
                $0.lastFocusRefresh = CFAbsoluteTimeGetCurrent()
            }
            return
        }

        AXUIElementSetMessagingTimeout(element, 0.04)

        let role = copyStringAttribute(element, kAXRoleAttribute as CFString)
        let subrole = copyStringAttribute(element, kAXSubroleAttribute as CFString)
        let isEditable = copyBoolAttribute(element, "AXEditable" as CFString)
        let isValueSettable = isAttributeSettable(element, kAXValueAttribute as CFString)
        let hasTextSelectionRange = hasAttribute(element, kAXSelectedTextRangeAttribute as CFString)

        var isText = TextInputClassifier.isTextInput(
            role: role,
            subrole: subrole,
            isEditable: isEditable,
            isValueSettable: isValueSettable,
            hasTextSelectionRange: hasTextSelectionRange,
            bundleIdentifier: bundleID
        )

        // Check immediate parent if focused on inline AXStaticText inside an input/editor.
        if !isText && role == "AXStaticText", let parent = copyElementAttribute(element, kAXParentAttribute as CFString) {
            AXUIElementSetMessagingTimeout(parent, 0.04)
            let pRole = copyStringAttribute(parent, kAXRoleAttribute as CFString)
            let pSubrole = copyStringAttribute(parent, kAXSubroleAttribute as CFString)
            let pEditable = copyBoolAttribute(parent, "AXEditable" as CFString)
            let pSettable = isAttributeSettable(parent, kAXValueAttribute as CFString)
            isText = TextInputClassifier.isTextInput(
                role: pRole,
                subrole: pSubrole,
                isEditable: pEditable,
                isValueSettable: pSettable,
                hasTextSelectionRange: false,
                bundleIdentifier: bundleID
            )
        }

        let resolvedIsText = isText
        cache.withLock {
            $0.isFocusedInTextInput = resolvedIsText
            $0.lastFocusRefresh = CFAbsoluteTimeGetCurrent()
        }
    }

    private func performScrollQuery(at point: CGPoint) {
        let systemWide = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(systemWide, 0.04)

        var hitElement: AXUIElement?
        let err = AXUIElementCopyElementAtPosition(systemWide, Float(point.x), Float(point.y), &hitElement)
        guard err == .success, let startElement = hitElement else {
            updateScrollCache(.unknown, point: point)
            return
        }

        // Walk up the ancestor chain looking for explicitly non-scrollable desktop/menu chrome
        // or a native Apple app's AXScrollArea with a live scrollbar at its exact 0.0/1.0 limit.
        // Third-party, Electron, and Chromium scrollbars often report stale 0.0/1.0 values, so
        // only enforce scrollbar-edge suppression on native `com.apple.*` apps.
        let bundleID = frontmostAppProvider().bundleID
        let isAppleNativeApp = bundleID?.hasPrefix("com.apple.") ?? false
        var current: AXUIElement? = startElement
        var sawNonScrollableChrome = false
        var sawWebArea = false

        for _ in 0..<24 {
            guard let el = current else { break }
            AXUIElementSetMessagingTimeout(el, 0.04)
            let role = copyStringAttribute(el, kAXRoleAttribute as CFString)

            if role == "AXWebArea" {
                sawWebArea = true
            }
            if TextInputClassifier.isNonScrollableChrome(role: role) {
                sawNonScrollableChrome = true
            }

            if role == "AXScrollArea" {
                guard isAppleNativeApp && (!sawWebArea || bundleID == "com.apple.Safari") else {
                    updateScrollCache(.unknown, point: point)
                    return
                }
                if let vBar = copyElementAttribute(el, kAXVerticalScrollBarAttribute as CFString) {
                    AXUIElementSetMessagingTimeout(vBar, 0.04)
                    let enabled = copyBoolAttribute(vBar, kAXEnabledAttribute as CFString) ?? true
                    let minVal = copyDoubleAttribute(vBar, kAXMinValueAttribute as CFString) ?? 0.0
                    let maxVal = copyDoubleAttribute(vBar, kAXMaxValueAttribute as CFString) ?? 1.0
                    if enabled && maxVal > minVal, let val = copyDoubleAttribute(vBar, kAXValueAttribute as CFString) {
                        let normalized = (val - minVal) / (maxVal - minVal)
                        updateScrollCache(ScrollBounds.fromScrollBarValue(normalized), point: point)
                        return
                    }
                }
                updateScrollCache(.unknown, point: point)
                return
            }

            current = copyElementAttribute(el, kAXParentAttribute as CFString)
        }

        updateScrollCache(sawNonScrollableChrome ? .none : .unknown, point: point)
    }

    private func updateScrollCache(_ bounds: ScrollBounds, point: CGPoint) {
        cache.withLock {
            $0.scrollBounds = bounds
            $0.scrollPoint = point
            $0.lastScrollRefresh = CFAbsoluteTimeGetCurrent()
        }
    }

    private func copyStringAttribute(_ element: AXUIElement, _ attribute: CFString) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute, &value) == .success else { return nil }
        return value as? String
    }

    private func copyBoolAttribute(_ element: AXUIElement, _ attribute: CFString) -> Bool? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute, &value) == .success else { return nil }
        if let number = value as? NSNumber {
            return number.boolValue
        }
        return nil
    }

    private func copyDoubleAttribute(_ element: AXUIElement, _ attribute: CFString) -> Double? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute, &value) == .success else { return nil }
        if let number = value as? NSNumber {
            return number.doubleValue
        }
        return nil
    }

    private func isAttributeSettable(_ element: AXUIElement, _ attribute: CFString) -> Bool {
        var settable: DarwinBoolean = false
        guard AXUIElementIsAttributeSettable(element, attribute, &settable) == .success else { return false }
        return settable.boolValue
    }

    private func hasAttribute(_ element: AXUIElement, _ attribute: CFString) -> Bool {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, attribute, &value) == .success && value != nil
    }

    private func copyElementAttribute(_ element: AXUIElement, _ attribute: CFString) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute, &value) == .success,
              let value,
              CFGetTypeID(value) == AXUIElementGetTypeID() else {
            return nil
        }
        return (value as! AXUIElement)
    }
}

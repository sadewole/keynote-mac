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
        "AXSecureTextField"
    ]

    private static let textInputSubroles: Set<String> = [
        "AXSearchField",
        "AXSecureTextField"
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

    private static let nonScrollableChromeRoles: Set<String> = [
        "AXDesktop",
        "AXMenuBar",
        "AXMenuBarItem",
        "AXMenu",
        "AXToolbar",
        "AXDock"
    ]

    public static func isNonScrollableChrome(role: String?) -> Bool {
        guard let role else { return false }
        return nonScrollableChromeRoles.contains(role)
    }

    public static func isTextInput(
        role: String?,
        subrole: String?,
        isEditable: Bool?,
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
        return false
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
    private let frontmostBundleProvider: @Sendable () -> String?

    public init(frontmostBundleProvider: @escaping @Sendable () -> String? = { nil }) {
        self.frontmostBundleProvider = frontmostBundleProvider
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
        let bundleID = frontmostBundleProvider()
        if TextInputClassifier.isTextInput(role: nil, subrole: nil, isEditable: nil, bundleIdentifier: bundleID) {
            cache.withLock {
                $0.isFocusedInTextInput = true
                $0.lastFocusRefresh = CFAbsoluteTimeGetCurrent()
            }
            return
        }

        let systemWide = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(systemWide, 0.04)

        var focusedObj: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(systemWide, kAXFocusedUIElementAttribute as CFString, &focusedObj)
        guard err == .success, let focusedObj, CFGetTypeID(focusedObj) == AXUIElementGetTypeID() else {
            // No focused element or unsupported attribute means focus is not inside a text input.
            if err == .noValue || err == .attributeUnsupported {
                cache.withLock {
                    $0.isFocusedInTextInput = false
                    $0.lastFocusRefresh = CFAbsoluteTimeGetCurrent()
                }
            }
            return
        }

        let element = focusedObj as! AXUIElement
        AXUIElementSetMessagingTimeout(element, 0.04)

        let role = copyStringAttribute(element, kAXRoleAttribute as CFString)
        let subrole = copyStringAttribute(element, kAXSubroleAttribute as CFString)
        let isEditable = copyBoolAttribute(element, "AXEditable" as CFString)
        let isText = TextInputClassifier.isTextInput(
            role: role,
            subrole: subrole,
            isEditable: isEditable,
            bundleIdentifier: bundleID
        )

        cache.withLock {
            $0.isFocusedInTextInput = isText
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

        // Walk up the ancestor chain looking for an AXScrollArea with a readable scrollbar.
        // Only suppress scroll sound when we are certain (explicit scrollbar at 0.0/1.0, or
        // explicitly non-scrollable macOS chrome like Desktop / MenuBar / Toolbar).
        // For Electron, Chrome, Terminal, and custom scroll views without native AXScrollBar,
        // fall back to `.unknown` so valid scrolling always makes sound.
        var current: AXUIElement? = startElement
        var sawNonScrollableChrome = false

        for _ in 0..<24 {
            guard let el = current else { break }
            AXUIElementSetMessagingTimeout(el, 0.04)
            let role = copyStringAttribute(el, kAXRoleAttribute as CFString)

            if TextInputClassifier.isNonScrollableChrome(role: role) {
                sawNonScrollableChrome = true
            }

            if role == "AXScrollArea" {
                if let vBar = copyElementAttribute(el, kAXVerticalScrollBarAttribute as CFString) {
                    AXUIElementSetMessagingTimeout(vBar, 0.04)
                    if let val = copyDoubleAttribute(vBar, kAXValueAttribute as CFString) {
                        updateScrollCache(ScrollBounds.fromScrollBarValue(val), point: point)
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

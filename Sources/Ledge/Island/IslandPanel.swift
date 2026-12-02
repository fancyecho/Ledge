import AppKit
import SwiftUI

/// A transparent, click-through window over the notch, above the menu bar on every Space.
final class IslandPanel: NSPanel {
    init() {
        super.init(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        hidesOnDeactivate = false
        isMovable = false
        ignoresMouseEvents = true
        acceptsMouseMovedEvents = true
        animationBehavior = .none
        isReleasedWhenClosed = false
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// The island belongs over the menu bar, where AppKit would otherwise refuse to put a window.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}

/// Lets a click on the island act right away instead of first "activating" the window.
final class IslandHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Subtle, rate-limited trackpad haptics so interactions feel tactile without ever buzzing the hand.
enum Haptics {
    static var enabled = true
    private static var lastFiredAt: TimeInterval = 0
    private static let minInterval: TimeInterval = 0.045

    /// Whisper-light tactile tap: button clicks, expand/collapse, tray copy.
    static func soft() {
        perform(.generic)
    }

    /// Crisp subtle detent: gesture threshold crossing, edge bound, mic mute toggle, drop-zone switch.
    static func tick() {
        perform(.alignment)
    }

    /// Clean confirmation: drop launch, tray stash, track skip commit.
    static func confirm() {
        perform(.levelChange)
    }

    private static func perform(_ pattern: NSHapticFeedbackManager.FeedbackPattern) {
        guard enabled else { return }
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastFiredAt >= minInterval else { return }
        lastFiredAt = now
        NSHapticFeedbackManager.defaultPerformer.perform(pattern, performanceTime: .now)
    }
}

func withoutAnimation(_ body: () -> Void) {
    var transaction = Transaction()
    transaction.disablesAnimations = true
    withTransaction(transaction, body)
}

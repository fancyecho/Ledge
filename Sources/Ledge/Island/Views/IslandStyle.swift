import AppKit
import SwiftUI

// The island's small design system: one type ramp, four text emphasis levels and a named set of
// motions. Views pick from these instead of inventing their own numbers, so the island stays one
// coherent object as it grows, and accessibility settings apply in one place.

// MARK: - Type

/// Three sizes, two points apart, so each step reads as a step. Weight carries the rest.
enum IslandType {
    /// Second lines, times, counts, labels beside the notch.
    case small
    /// Banner text and values, tile names.
    case body
    /// The song: the one thing on the island that should be read first.
    case title

    var size: CGFloat {
        switch self {
        case .small: 11
        case .body: 13
        case .title: 15
        }
    }
}

extension Font {
    static func island(_ type: IslandType, weight: Font.Weight = .regular, design: Font.Design = .default) -> Font {
        .system(size: type.size, weight: weight, design: design)
    }

    /// The symbol that leads a banner, a touch larger than the text beside it.
    static func islandGlyph(_ weight: Font.Weight = .semibold) -> Font {
        .system(size: 14, weight: weight)
    }
}

// MARK: - Metrics

/// Distances shared by views that have to line up with each other.
enum IslandMetrics {
    /// Side margin of everything in the open island: the wings, the player, the Tray, the drop zone.
    static let expandedInset: CGFloat = 18
    /// Side margin of a banner beside the notch.
    static let bannerInset: CGFloat = 14
    /// Clear space between a banner's content and the camera housing, which hides whatever is under it.
    static let notchClearance: CGFloat = 8

    /// The player. The artwork that flies in from the wing lands exactly on these numbers.
    enum Player {
        static let top: CGFloat = 10
        static let artwork: CGFloat = 64
        static let artworkRadius: CGFloat = 14
        static let progress: CGFloat = 14
        static let lyric: CGFloat = 16
        static let rowSpacing: CGFloat = 10
        static let bottom: CGFloat = 13
    }
}

// MARK: - Ink

/// White text on the island's black, in four emphasis levels. The lowest still clears WCAG AA
/// (4.5:1) at small sizes; with Increase Contrast on, the three lower levels each step up.
struct Ink: ShapeStyle {
    enum Level {
        case primary, secondary, tertiary, quaternary
    }

    let level: Level

    func opacity(increasedContrast: Bool) -> Double {
        switch (level, increasedContrast) {
        case (.primary, _): 0.92
        case (.secondary, false): 0.75
        case (.secondary, true): 0.88
        case (.tertiary, false): 0.58
        case (.tertiary, true): 0.78
        case (.quaternary, false): 0.48
        case (.quaternary, true): 0.70
        }
    }

    func resolve(in environment: EnvironmentValues) -> Color {
        Color.white.opacity(opacity(increasedContrast: environment.colorSchemeContrast == .increased))
    }
}

extension ShapeStyle where Self == Ink {
    static func ink(_ level: Ink.Level) -> Ink { Ink(level: level) }
}

// MARK: - Motion

/// Every animation on the island is one of these. Reduce Motion turns the springs into short eases
/// here; whatever moves on its own (the waveform, scrolling titles, AirDrop's rings) holds still where
/// it is drawn.
enum IslandMotion {
    /// For code outside a view; views read `accessibilityReduceMotion`, which also updates them live.
    static var reduced: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    private static func spring(_ mass: Double, _ stiffness: Double, _ damping: Double, orEase seconds: Double) -> Animation {
        reduced ? .easeOut(duration: seconds) : .interpolatingSpring(mass: mass, stiffness: stiffness, damping: damping)
    }

    /// Opening, and things arriving: a touch of overshoot.
    static var open: Animation { spring(0.9, 360, 27, orEase: 0.18) }
    /// Closing, and things leaving: settles without bouncing.
    static var close: Animation {
        reduced ? .easeInOut(duration: 0.16) : .interpolatingSpring(mass: 0.85, stiffness: 420, damping: 35)
    }
    /// Hover growth and small changes of state inside the island.
    static var hover: Animation { spring(0.75, 420, 28, orEase: 0.14) }
    /// Springing back after an elastic stretch.
    static var stretch: Animation { spring(0.7, 440, 24, orEase: 0.16) }
    /// A quick push that comes straight back: track-skip nudge, edge pulse.
    static var kick: Animation { spring(0.62, 460, 24, orEase: 0.1) }
    /// A button going down under the pointer.
    static var press: Animation { spring(0.6, 480, 24, orEase: 0.08) }
    /// Slow fills that draw the eye once, such as battery levels.
    static var settle: Animation { spring(0.9, 300, 30, orEase: 0.2) }
    /// One piece of content replacing another in place.
    static var swap: Animation { .smooth(duration: 0.24) }
    /// Leaving quickly, so a replacement is never held up.
    static var exit: Animation { .easeOut(duration: 0.12) }
    /// Hover highlights.
    static var highlight: Animation { .easeOut(duration: 0.14) }
    /// Following a finger exactly.
    static var tracking: Animation { .interactiveSpring(duration: 0.10) }
    /// Audio meter bars: fast and light.
    static var meter: Animation { .interpolatingSpring(mass: 0.24, stiffness: 580, damping: 28) }
    /// Slow color drift behind the player.
    static var ambient: Animation { .smooth(duration: 0.65) }

    /// Letting go of a gesture, carrying the finger's speed into the spring.
    static func release(velocity: CGFloat) -> Animation {
        reduced
            ? .easeOut(duration: 0.18)
            : .interpolatingSpring(mass: 0.9, stiffness: 360, damping: 27, initialVelocity: Double(max(-12, min(12, velocity))))
    }
}

import CoreGraphics
import Foundation

/// The arithmetic of one two-finger swipe on the island: which way it goes, how far the island
/// follows, and where it ends up when the fingers lift. No events or views, so it can be tested.
struct SwipeGesture {
    enum Axis: Equatable {
        case undecided, vertical, horizontal
    }

    /// Finger travel (pt) before the swipe commits to an axis.
    static let axisSlop: CGFloat = 6
    /// Vertical travel (pt) that takes the island all the way open or closed.
    static let fullTravel: CGFloat = 68
    /// Horizontal travel (pt) that fully arms a track skip.
    static let skipTravel: CGFloat = 56
    /// How far (0...1) a sideways swipe must go before letting go skips the track.
    static let skipArmedAt: CGFloat = 0.65
    /// A flick this fast decides open/closed on its own, however short.
    static let flickVelocity: CGFloat = 1.8

    let startedExpanded: Bool
    private(set) var travel = CGSize.zero
    private(set) var axis = Axis.undecided
    private var lastVerticalDelta: CGFloat = 0

    init(startedExpanded: Bool) {
        self.startedExpanded = startedExpanded
    }

    /// Adds one event's movement (positive dy pulls down, negative dx points to the next track).
    /// Returns true when this event settled the axis.
    @discardableResult
    mutating func add(dx: CGFloat, dy: CGFloat) -> Bool {
        travel.width += dx
        travel.height += dy
        lastVerticalDelta = dy
        guard axis == .undecided, hypot(travel.width, travel.height) >= Self.axisSlop else { return false }
        // Slightly favor vertical: opening is the main thing people do here.
        axis = abs(travel.height) >= abs(travel.width) * 0.9 ? .vertical : .horizontal
        return true
    }

    /// 0 = closed, 1 = open, rubber-banding a little past either end.
    var expandProgress: CGFloat {
        let raw = (startedExpanded ? 1 : 0) + travel.height / Self.fullTravel
        if raw > 1 { return 1 + 0.12 * (1 - exp(-(raw - 1) * 2.5)) }
        if raw < 0 { return -0.06 * (1 - exp(raw * 2.5)) }
        return raw
    }

    /// Past the point where letting go flips the island's state (a detent tick marks it).
    var crossesThreshold: Bool {
        startedExpanded ? expandProgress <= Self.closeThreshold : expandProgress >= Self.openThreshold
    }

    /// -1...1 toward previous (positive) or next (negative), rubber-banding past a full swipe.
    var skipProgress: CGFloat {
        let normalized = travel.width / Self.skipTravel
        guard abs(normalized) > 1 else { return normalized }
        let excess = abs(normalized) - 1
        return (1 + 0.18 * (1 - exp(-excess * 2.5))) * (normalized < 0 ? -1 : 1)
    }

    var isSkipArmed: Bool { abs(skipProgress) >= Self.skipArmedAt }

    /// Speed of the last movement, in the units the release spring takes.
    var releaseVelocity: CGFloat { lastVerticalDelta / 12 }

    /// Whether the island should end open once the fingers lift.
    func endsOpen(cancelled: Bool) -> Bool {
        if cancelled { return startedExpanded }
        let progress = expandProgress
        if startedExpanded {
            return !(progress <= Self.closeThreshold || releaseVelocity < -Self.flickVelocity)
        }
        return progress >= Self.openThreshold || releaseVelocity > Self.flickVelocity
    }

    private static let openThreshold: CGFloat = 0.42
    private static let closeThreshold: CGFloat = 0.58
}

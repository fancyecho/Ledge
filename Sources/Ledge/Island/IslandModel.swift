import AppKit
import SwiftUI

/// Where the island lives: a screen and the camera housing it hangs from.
struct NotchGeometry: Equatable {
    var screenFrame: CGRect
    /// The hardware notch, or a virtual one in the middle of the menu bar on screens without one.
    var notchSize: CGSize
    var hasNotch: Bool

    init(screen: NSScreen?) {
        guard let screen else {
            screenFrame = CGRect(x: 0, y: 0, width: 1440, height: 900)
            notchSize = CGSize(width: 150, height: 24)
            hasNotch = false
            return
        }
        screenFrame = screen.frame
        if screen.safeAreaInsets.top > 0, let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            notchSize = CGSize(width: right.minX - left.maxX, height: screen.safeAreaInsets.top)
            hasNotch = true
        } else {
            let menuBar = screen.frame.maxY - screen.visibleFrame.maxY
            notchSize = CGSize(width: 150, height: menuBar > 0 ? menuBar : 24)
            hasNotch = false
        }
    }

    /// The screen the island belongs on for the chosen display setting.
    static func preferredScreen(for display: IslandDisplay = .automatic) -> NSScreen? {
        switch display {
        case .automatic:
            // The built-in display while it has a notch (and the lid is open), otherwise the menu bar screen.
            NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.screens.first
        case .main:
            NSScreen.screens.first
        case .pointer:
            screen(containing: NSEvent.mouseLocation) ?? NSScreen.screens.first
        }
    }

    static func screen(containing point: NSPoint) -> NSScreen? {
        NSScreen.screens.first { NSMouseInRect(point, $0.frame, false) }
    }
}

/// Which screen the island lives on (Settings › Island).
enum IslandDisplay: String, CaseIterable {
    /// The notched built-in screen when there is one, else the menu bar screen.
    case automatic
    /// The screen with the menu bar.
    case main
    /// Whichever screen the pointer is on, following it from screen to screen.
    case pointer
}

/// Where something to AirDrop or put in the Tray comes from, besides a drag.
enum ShareSource {
    case chooseFiles, clipboard
}

/// The ways of using the island that the first-run guide asks to try.
enum IslandInteraction: Hashable {
    /// Rested the pointer on the notch, or clicked it.
    case opened
    /// Pulled it open or pushed it shut with two fingers.
    case pulled
    case skipped, dropped, shortcut
}

/// Which half of the dual drop-zone the dragged parcel is hovering over.
enum DropTarget: Equatable {
    case none, tray, airDrop
}

/// Which view is shown inside the expanded island when both media and stashed tray items exist.
enum ExpandedPage: Equatable {
    case main, tray
}

enum LevelKind: Equatable {
    case volume, brightness, keyboard
}

struct LevelHUD: Equatable {
    var kind: LevelKind
    var value: Double
    var isMuted = false
    var route: AudioRoute?

    var isSilent: Bool { kind == .volume && (isMuted || value < 0.001) }
}

/// A short-lived message from the island.
enum IslandBanner: Equatable {
    case level(LevelHUD)
    case device(BluetoothDevice, connected: Bool)
    case power(PowerEvent)
    case route(AudioRoute)
    case track
    case airDrop(AirDropStatus)
    case tray(count: Int)
    case mic(muted: Bool)
    /// A newer Ledge is out.
    case update(version: String)
    /// Accessibility was granted before but isn't now, typically right after an update.
    case accessibilityLost

    enum Kind: Equatable {
        case level, device, power, route, track, airDrop, tray, mic, update, accessibilityLost
    }

    /// Banners of the same kind update in place instead of closing and reopening.
    var kind: Kind {
        switch self {
        case .level: .level
        case .device: .device
        case .power: .power
        case .route: .route
        case .track: .track
        case .airDrop: .airDrop
        case .tray: .tray
        case .mic: .mic
        case .update: .update
        case .accessibilityLost: .accessibilityLost
        }
    }

    var subject: String {
        switch self {
        case .device(let device, let connected): "device \(device.id) \(connected)"
        case .route(let route): "route \(route.name)"
        default: "\(kind)"
        }
    }

    /// Something to click. The pointer coming near is on its way to the button, so it must not open
    /// the island and take the button away.
    var isActionable: Bool {
        switch kind {
        case .update, .accessibilityLost: true
        case .level, .device, .power, .route, .track, .airDrop, .tray, .mic: false
        }
    }

    /// Status stretches out sideways at the notch's height; track changes drop slightly below it.
    var dropsDown: Bool {
        switch kind {
        case .track: true
        case .level, .device, .power, .route, .airDrop, .tray, .mic, .update, .accessibilityLost: false
        }
    }
}

/// How a parcel sent by AirDrop is getting on.
enum AirDropStatus: Equatable {
    case sending(label: String)
    case sent(count: Int)
    case failed
}

/// Something dragged up to the island toward the Dual Drop-Zone (Left: Tray, Right: AirDrop).
struct DropSession: Equatable {
    var icons: [NSImage]
    var label: String
    var count: Int
    var target: DropTarget = .none
    /// Let go over AirDrop: the parcel rises into the camera before the sheet opens.
    var isLaunching = false

    var isTargeted: Bool { target != .none }
}

/// What sits in the wings beside the notch while nothing else is going on.
struct LiveActivity: Equatable {
    enum Leading: Equatable {
        case artwork
        case mic(muted: Bool)
        /// The screen is locked; `unlocked` plays for a moment as it opens.
        case locked, unlocked
    }

    enum Trailing: Equatable {
        case equalizer
        case mic(muted: Bool)
    }

    var leading: Leading?
    var trailing: Trailing?
    /// True when the user is in a call/recording while music is also showing on the left.
    var micActive = false
    var micMuted = false

    var wing: CGFloat {
        // Slightly roomier wing when showing mic badge alongside artwork.
        if leading == .artwork, micActive { return 62 }
        return 42
    }
}

enum IslandState: Equatable {
    case idle
    case live(LiveActivity)
    case banner(IslandBanner)
    case expanded
    case drop
}

/// The island's outline for one state. `width` includes the concave shoulders flaring into the menu bar.
struct IslandLayout: Equatable {
    var width: CGFloat
    var height: CGFloat
    var shoulder: CGFloat
    var cornerRadius: CGFloat
    var shadowOpacity: Double
    var rimOpacity: Double
    var isHidden = false

    init(body: CGSize, shoulder: CGFloat, cornerRadius: CGFloat, shadowOpacity: Double, rimOpacity: Double = 0, isHidden: Bool = false) {
        width = body.width + shoulder * 2
        height = body.height
        self.shoulder = shoulder
        self.cornerRadius = cornerRadius
        self.shadowOpacity = shadowOpacity
        self.rimOpacity = rimOpacity
        self.isHidden = isHidden
    }

    /// Smooth linear interpolation between two outlines for real-time finger-driven gesture morphing.
    static func lerp(_ a: IslandLayout, _ b: IslandLayout, t: CGFloat) -> IslandLayout {
        let clampedT = max(-0.08, min(1.12, t))
        return IslandLayout(
            body: CGSize(
                width: (a.width - a.shoulder * 2) + ((b.width - b.shoulder * 2) - (a.width - a.shoulder * 2)) * clampedT,
                height: max(a.height + (b.height - a.height) * clampedT, a.height * 0.94)
            ),
            shoulder: max(a.shoulder + (b.shoulder - a.shoulder) * clampedT, 0),
            cornerRadius: max(a.cornerRadius + (b.cornerRadius - a.cornerRadius) * clampedT, 8),
            shadowOpacity: max(0, min(1, a.shadowOpacity + (b.shadowOpacity - a.shadowOpacity) * Double(clampedT))),
            rimOpacity: max(0, min(1, a.rimOpacity + (b.rimOpacity - a.rimOpacity) * Double(clampedT))),
            isHidden: clampedT <= 0.02 ? a.isHidden : false
        )
    }
}

/// Computes pointer speed so fast sweeps across the menu bar don't accidentally open the island,
/// while deliberate slowdowns over the notch feel instantaneous.
struct PointerVelocity {
    static let slowThreshold: CGFloat = 260
    static let fastThreshold: CGFloat = 550

    private var lastPoint: CGPoint?
    private var lastTime: TimeInterval = 0
    private(set) var speed: CGFloat = 0

    mutating func sample(point: CGPoint, at time: TimeInterval) -> CGFloat {
        defer {
            lastPoint = point
            lastTime = time
        }
        guard let lastPoint else {
            speed = 0
            return 0
        }
        let dt = time - lastTime
        guard dt > 0.001, dt < 0.25 else {
            speed = 0
            return 0
        }
        let dist = hypot(point.x - lastPoint.x, point.y - lastPoint.y)
        let instant = dist / CGFloat(dt)
        speed = speed == 0 ? instant : speed * 0.45 + instant * 0.55
        return speed
    }

    mutating func reset() {
        lastPoint = nil
        lastTime = 0
        speed = 0
    }
}

@Observable
final class IslandModel {
    /// The widest one side of a banner may get; longer names are shortened from there.
    static let maxBannerContent: CGFloat = 132
    static let maxBannerWing = maxBannerContent + IslandMetrics.bannerInset + IslandMetrics.notchClearance

    /// Whole points, so text beside the notch stays on the pixel grid.
    static func bannerWing(forContent width: CGFloat) -> CGFloat {
        min(width.rounded(.up) + IslandMetrics.bannerInset + IslandMetrics.notchClearance, maxBannerWing)
    }

    static let bannerDrop: CGFloat = 46
    static let lyricDrop: CGFloat = 22
    /// Leaves each wing of the open island room for "AirPods Pro" or "MacBook Air" beside its symbol.
    static let expandedExtraWidth: CGFloat = 232
    static let idleExpandedDrop: CGFloat = 80
    static let trayExpandedDrop: CGFloat = 120
    static let dropDrop: CGFloat = 102
    static let windowMargin: CGFloat = 36

    var geometry: NotchGeometry
    var isExpanded = false
    var expandedPage: ExpandedPage = .main
    var banner: IslandBanner?
    var live: LiveActivity?
    var isHovering = false
    /// Swells as if hovered, without the pointer: the first-run guide pointing at the notch.
    var isBeckoning = false
    var inlineLevel: LevelHUD?
    var isLocked = false
    var isFullScreenSuppressed = false
    var hasTrack = false
    /// The track has a length, so the player shows its progress; a live stream has none.
    var hasTimeline = true
    var hasTrayItems = false
    var showsLiveLyrics = false
    var drop: DropSession?
    /// Live horizontal finger-swipe progress (-1.15...1.15) or impulse kick when switching tracks.
    var mediaNudge: CGFloat = 0
    /// Real-time vertical two-finger gesture morph progress (nil when idle, 0 = collapsed, 1 = expanded).
    var gestureExpand: CGFloat?
    /// How far a banner reaches out on each side of the notch. The banner measures itself and sets
    /// this, so text is never squeezed and nothing ends up behind the camera.
    var bannerWing: CGFloat = 98
    /// Rubber-band stretch (in pt) when hitting 0% / 100% bounds on volume or brightness.
    var edgeStretch: CGFloat = 0

    /// The player's own volume bar is in use (or just was): its changes needn't echo as a HUD.
    @ObservationIgnored var playerVolumeQuietUntil = Date.distantPast

    /// A bar on the island is being dragged; the pointer may leave the island until it's let go.
    @ObservationIgnored var isAdjusting = false

    @ObservationIgnored var expandHandler: (() -> Void)?
    @ObservationIgnored var levelHandler: ((LevelKind, Double) -> Void)?
    @ObservationIgnored var levelBoundHandler: ((CGFloat) -> Void)?
    @ObservationIgnored var settingsHandler: ((SettingsTab) -> Void)?
    @ObservationIgnored var dropHandler: (() -> Bool)?
    @ObservationIgnored var shareHandler: ((ShareSource) -> Void)?
    @ObservationIgnored var stashHandler: ((ShareSource) -> Void)?
    @ObservationIgnored var bannerActionHandler: (() -> Void)?
    /// A Tray card is being dragged out; that drag isn't something new for the drop zone.
    @ObservationIgnored var trayDragHandler: (() -> Void)?
    @ObservationIgnored var shareParcelHandler: ((ShareParcel) -> Void)?
    @ObservationIgnored var micToggleHandler: (() -> Void)?

    init(geometry: NotchGeometry) {
        self.geometry = geometry
    }

    var state: IslandState {
        if drop != nil { return .drop }
        if isExpanded { return .expanded }
        if let banner { return .banner(banner) }
        if let live { return .live(live) }
        return .idle
    }

    /// Resting state underneath expansion (used as interpolation anchor during real-time gesture drag).
    var restState: IslandState {
        if let live { return .live(live) }
        return .idle
    }

    /// Continuous expansion progress (0 = collapsed, 1 = expanded), seamlessly bridging finger drag & spring state.
    var effectiveExpandProgress: CGFloat {
        if let gestureExpand { return max(0, min(1, gestureExpand)) }
        return isExpanded ? 1 : 0
    }

    var layout: IslandLayout {
        if let gestureExpand, drop == nil {
            let from = layout(for: restState, hovering: false)
            let to = layout(for: .expanded, hovering: false)
            return IslandLayout.lerp(from, to, t: gestureExpand)
        }
        return layout(for: state, hovering: isHovering || isBeckoning)
    }

    func layout(for state: IslandState, hovering: Bool) -> IslandLayout {
        let notch = geometry.notchSize
        let stretchExtra = abs(edgeStretch)
        switch state {
        case .idle where hovering:
            return IslandLayout(
                body: CGSize(width: notch.width + 14, height: notch.height + 4),
                shoulder: 7,
                cornerRadius: 13,
                shadowOpacity: 0.25,
                rimOpacity: 0.55
            )
        case .idle:
            return IslandLayout(
                body: notch,
                shoulder: 0,
                cornerRadius: 10,
                shadowOpacity: 0,
                rimOpacity: 0,
                isHidden: !geometry.hasNotch
            )
        case .live(let live):
            let grow: CGFloat = hovering ? 8 : 0
            if showsLiveLyrics && !isLocked {
                return IslandLayout(
                    body: CGSize(width: max(notch.width + live.wing * 2 + 64, 290) + grow, height: notch.height + Self.lyricDrop + grow * 0.25),
                    shoulder: 9,
                    cornerRadius: 16,
                    shadowOpacity: 0.32,
                    rimOpacity: hovering ? 0.72 : 0.48
                )
            }
            return IslandLayout(
                body: CGSize(width: notch.width + live.wing * 2 + grow, height: notch.height + grow * 0.25),
                shoulder: 7,
                cornerRadius: 12,
                shadowOpacity: 0.22,
                rimOpacity: hovering ? 0.6 : 0.35
            )
        case .banner(let banner) where banner.dropsDown:
            return IslandLayout(
                body: CGSize(width: notch.width + 188, height: notch.height + Self.bannerDrop),
                shoulder: 11,
                cornerRadius: 22,
                shadowOpacity: 0.42,
                rimOpacity: 0.85
            )
        case .banner:
            return IslandLayout(
                body: CGSize(width: notch.width + bannerWing * 2 + stretchExtra, height: notch.height),
                shoulder: 7,
                cornerRadius: 12,
                shadowOpacity: 0.28,
                rimOpacity: 0.65
            )
        case .expanded:
            let drop: CGFloat
            if hasTrack && expandedPage == .main {
                drop = Self.playerDrop(timeline: hasTimeline, lyrics: showsLiveLyrics)
            } else if hasTrayItems && !isLocked {
                drop = Self.trayExpandedDrop
            } else {
                drop = Self.idleExpandedDrop
            }
            return IslandLayout(
                body: CGSize(width: max(notch.width + Self.expandedExtraWidth, 396) + stretchExtra, height: notch.height + drop),
                shoulder: 14,
                cornerRadius: 26,
                shadowOpacity: 0.54,
                rimOpacity: 1.0
            )
        case .drop:
            let grow: CGFloat = drop?.isTargeted == true ? 12 : 0
            return IslandLayout(
                body: CGSize(width: max(notch.width + Self.expandedExtraWidth + 16, 412) + grow, height: notch.height + Self.dropDrop + grow * 0.4),
                shoulder: 14,
                cornerRadius: 26,
                shadowOpacity: 0.54,
                rimOpacity: 1.0
            )
        }
    }

    /// The player is as tall as what it shows: a stream without a length has no empty row for one.
    static func playerDrop(timeline: Bool, lyrics: Bool) -> CGFloat {
        typealias Player = IslandMetrics.Player
        return Player.top + Player.artwork + Player.bottom
            + (timeline ? Player.rowSpacing + Player.progress : 0)
            + (lyrics ? Player.rowSpacing + Player.lyric : 0)
    }

    var windowSize: CGSize {
        let notch = geometry.notchSize
        let maxBodyWidth = max(max(notch.width + Self.expandedExtraWidth + 16, 412) + 36, notch.width + Self.maxBannerWing * 2 + 16)
        let maxBodyHeight = notch.height + max(Self.playerDrop(timeline: true, lyrics: true), Self.trayExpandedDrop, Self.dropDrop + 10) + 18
        return CGSize(
            width: maxBodyWidth + 28 + Self.windowMargin * 2,
            height: maxBodyHeight + Self.windowMargin
        )
    }

    func expand() {
        expandHandler?()
    }

    /// A click on the island itself: whatever the banner offers, or else open up.
    func clicked() {
        if !isExpanded, drop == nil, banner?.isActionable == true {
            bannerActionHandler?()
        } else {
            expand()
        }
    }

    /// Resting the pointer here may open the island. Not over a level bar, which is there to be
    /// dragged, nor over a banner with a button.
    var opensOnHover: Bool {
        guard !isExpanded, !isFullScreenSuppressed else { return false }
        guard let banner else { return true }
        return banner.kind != .level && !banner.isActionable
    }
}

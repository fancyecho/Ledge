import Foundation

/// Every preference key Ledge stores, in one place. Defaults live in `register()`, except the few
/// read before launching finishes (language, shortcut, update checks), which default in code.
enum Pref {
    static let language = "language"
    /// The island shortcut, JSON-encoded `HotKeyCombo`; empty data means "no shortcut".
    static let islandHotKey = "islandHotKey"
    static let checksForUpdates = "checksForUpdatesAutomatically"
    /// Points the updater at another feed (same JSON shape as GitHub's) for testing.
    static let updateFeedURL = "updateFeedURL"
    /// Ledge's icon in the menu bar; without it, opening Ledge again or right-clicking the island leads to Settings.
    static let showsMenuBarIcon = "showsMenuBarIcon"
    static let islandEnabled = "islandEnabled"
    static let islandHoverToExpand = "islandHoverToExpand"
    static let islandLevels = "islandLevels"
    static let islandNowPlaying = "islandNowPlaying"
    static let islandDevices = "islandDevices"
    static let islandBattery = "islandBattery"
    static let islandHaptics = "islandHaptics"
    static let islandAirDrop = "islandAirDrop"
    static let islandAskedAccessibility = "islandAskedAccessibility"
    /// Automatically step aside during full-screen video or games (HUDs still appear).
    static let islandAvoidFullScreen = "islandAvoidFullScreen"
    /// Only Now Playing steps aside in full screen (artwork, waveform, lyrics, track banners);
    /// everything else stays. Implied by `islandAvoidFullScreen`.
    static let islandHideNowPlayingInFullScreen = "islandHideNowPlayingInFullScreen"
    /// Show live meeting microphone indicator with one-click global hard mute.
    static let islandMicMonitor = "islandMicMonitor"
    /// Real-time CoreAudio Process Tap FFT spectrum (off = 0%-CPU CoreAnimation visualizer).
    static let islandRealTimeSpectrum = "islandRealTimeSpectrum"
    /// Restrained single-line synced lyrics via LRCLIB (off by default).
    static let islandLyrics = "islandLyrics"
    /// Which screen the island lives on: an `IslandDisplay` raw value.
    static let islandDisplay = "islandDisplay"
    /// Volume and brightness bars take semantic colors instead of crisp white.
    static let hudColorful = "hudColorful"
    static let hudShowsValue = "hudShowsValue"
    /// Seconds a volume or brightness HUD stays after the last change.
    static let hudDuration = "hudDuration"
    /// UIDs of microphones Ledge muted, so the mute can be released once nothing is using them.
    static let micMutedByLedge = "micMutedByLedge"
    /// Input gain per microphone UID, for devices Ledge mutes by turning them down.
    static let micGainsBeforeMute = "micGainsBeforeMute"
    /// The newest version the island has already announced.
    static let announcedUpdateVersion = "announcedUpdateVersion"
    /// The first-launch guide has been shown (it's never forced on anyone twice).
    static let onboardingShown = "onboardingShown"
    /// Accessibility was granted at some point, so losing it (an update can do that) is worth a word.
    static let accessibilityWasTrusted = "accessibilityWasTrusted"
    /// The version that last showed the "Accessibility was lost" reminder: once per version, no nagging.
    static let accessibilityReminderVersion = "accessibilityReminderVersion"

    static func register() {
        UserDefaults.standard.register(defaults: [
            showsMenuBarIcon: true,
            islandEnabled: true,
            islandHoverToExpand: true,
            islandLevels: true,
            islandNowPlaying: true,
            islandDevices: true,
            islandBattery: true,
            islandHaptics: true,
            islandAirDrop: true,
            islandAvoidFullScreen: true,
            islandHideNowPlayingInFullScreen: false,
            islandMicMonitor: true,
            islandRealTimeSpectrum: false,
            islandLyrics: false,
            islandDisplay: IslandDisplay.automatic.rawValue,
            hudColorful: false,
            hudShowsValue: false,
            hudDuration: 1.6,
        ])
    }
}

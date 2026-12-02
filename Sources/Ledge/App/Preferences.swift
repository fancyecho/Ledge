import Foundation

enum Pref {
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
    /// Show live meeting microphone indicator with one-click global hard mute.
    static let islandMicMonitor = "islandMicMonitor"
    /// Real-time CoreAudio Process Tap FFT spectrum (off = 0%-CPU CoreAnimation visualizer).
    static let islandRealTimeSpectrum = "islandRealTimeSpectrum"
    /// Restrained single-line synced lyrics via LRCLIB (off by default).
    static let islandLyrics = "islandLyrics"
    /// Volume and brightness bars take semantic colors instead of crisp white.
    static let hudColorful = "hudColorful"
    static let hudShowsValue = "hudShowsValue"
    /// Seconds a volume or brightness HUD stays after the last change.
    static let hudDuration = "hudDuration"

    static func register() {
        UserDefaults.standard.register(defaults: [
            islandEnabled: true,
            islandHoverToExpand: true,
            islandLevels: true,
            islandNowPlaying: true,
            islandDevices: true,
            islandBattery: true,
            islandHaptics: true,
            islandAirDrop: true,
            islandAvoidFullScreen: true,
            islandMicMonitor: true,
            islandRealTimeSpectrum: false,
            islandLyrics: false,
            hudColorful: false,
            hudShowsValue: false,
            hudDuration: 1.6,
        ])
    }
}

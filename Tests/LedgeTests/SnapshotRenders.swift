import AppKit
import SwiftUI
import Testing
@testable import Ledge

/// Renders the island's key states, the guide and Settings to PNGs for a look before shipping.
/// Skipped unless asked for:
///
///     LEDGE_SNAP_DIR=/tmp/ledge-snaps swift test --filter SnapshotRenders
@MainActor
struct SnapshotRenders {
    static let out = URL(fileURLWithPath: ProcessInfo.processInfo.environment["LEDGE_SNAP_DIR"] ?? "/tmp")

    func render<V: View>(_ view: V, size: CGSize, name: String, dark: Bool = true) {
        let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
        host.frame = CGRect(origin: .zero, size: size)
        host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: Self.out.appendingPathComponent(name + ".png"))
    }

    final class Services {
        let model = IslandModel(geometry: NotchGeometry(screen: nil))
        let media = NowPlayingService()
        let volume = SystemVolume()
        let bluetooth = BluetoothMonitor()
        let power = PowerMonitor()
        let microphone = MicrophoneMonitor()
        let spectrum = AudioSpectrumTap()
        let lyrics = LyricsService()
        let tray = TrayStore()
    }

    func island(_ s: Services) -> some View {
        IslandView()
            .environment(s.model).environment(s.media).environment(s.volume).environment(s.bluetooth)
            .environment(s.power).environment(s.microphone).environment(s.spectrum).environment(s.lyrics)
            .environment(s.tray).environment(AppSettings.shared).environment(Updater.shared)
            .background(Color(white: 0.35))
    }

    func playing(_ s: Services) {
        let line = #"{"album":"Album","artist":"Fleetwood Example","bundle":"com.apple.Music","duration":245,"elapsed":83,"playing":true,"rate":1,"timestamp":\#(Date().timeIntervalSince1970),"title":"A Song With A Fairly Long Title That Scrolls"}"#
        s.media.debugShow(NowPlayingReport(line: line)!)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["LEDGE_SNAP_DIR"] != nil))
    func snapshots() {
        let language = AppSettings.shared.language
        AppSettings.shared.language = .chinese
        defer { AppSettings.shared.language = language }
        let size = CGSize(width: 560, height: 210)

        let player = Services()
        playing(player)
        player.model.hasTrack = true
        player.model.isExpanded = true
        render(island(player), size: size, name: "1-player")

        let tray = Services()
        for i in 0..<7 {
            let url = URL(string: "https://example\(i).com")!
            tray.tray.stash(ShareParcel(kind: .link, items: [url]))
        }
        tray.model.hasTrayItems = true
        tray.model.isExpanded = true
        render(island(tray), size: size, name: "2-tray-overflow")

        tray.tray.clearWithUndo()
        render(island(tray), size: size, name: "3-tray-undo")

        let banners = Services()
        banners.model.banner = .update(version: "1.1.0")
        render(island(banners), size: CGSize(width: 560, height: 70), name: "4-update-banner")
        banners.model.banner = .accessibilityLost
        render(island(banners), size: CGSize(width: 560, height: 70), name: "5-accessibility-banner")
        banners.model.banner = .mic(muted: true)
        render(island(banners), size: CGSize(width: 560, height: 70), name: "6-mic-banner")

        let shelf = Services()
        shelf.model.isExpanded = true
        render(island(shelf), size: size, name: "7-quick-shelf")

        for page in OnboardingView.Page.allCases {
            render(OnboardingView(startingAt: page, finish: {}).environment(AppSettings.shared).environment(AudioSpectrumTap()), size: CGSize(width: 540, height: 500), name: "8-onboarding-\(page)", dark: false)
        }
        for tab in SettingsTab.allCases {
            render(SettingsPane(tab: tab).environment(AppSettings.shared).environment(Updater.shared)
                    .environment(AudioSpectrumTap()).environment(NowPlayingService()),
                   size: CGSize(width: SettingsTab.pageWidth, height: tab.pageHeight), name: "9-settings-\(tab)", dark: false)
        }
    }
}

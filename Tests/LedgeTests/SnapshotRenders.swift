import AppKit
import SwiftUI
import Testing
@testable import Ledge

/// Renders the island's key states, the guide and Settings to PNGs for a look before shipping, in
/// both languages. The camera housing is drawn on top in red, at a 13-inch MacBook Air's size:
/// nothing may end up under it. Skipped unless asked for:
///
///     LEDGE_SNAP_DIR=/tmp/ledge-snaps swift test --filter SnapshotRenders
@MainActor
struct SnapshotRenders {
    private nonisolated static let directory = ProcessInfo.processInfo.environment["LEDGE_SNAP_DIR"]
    private static let notch = CGSize(width: 179, height: 32)

    /// Collects views, lets them all settle at once, then draws them.
    private final class Sheet {
        private var shots: [(host: NSView, window: NSWindow, name: String)] = []

        func add<V: View>(_ name: String, _ size: CGSize, dark: Bool = true, _ view: V) {
            let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
            host.frame = CGRect(origin: .zero, size: size)
            host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            shots.append((host, window, name))
        }

        func write(to directory: URL) throws {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            RunLoop.main.run(until: Date().addingTimeInterval(1.5))
            for shot in shots {
                let rep = try #require(shot.host.bitmapImageRepForCachingDisplay(in: shot.host.bounds))
                shot.host.cacheDisplay(in: shot.host.bounds, to: rep)
                try rep.representation(using: .png, properties: [:])?.write(to: directory.appendingPathComponent(shot.name + ".png"))
            }
        }
    }

    private final class Services {
        let model = IslandModel(geometry: NotchGeometry(screen: nil))
        let media = NowPlayingService()
        let volume = SystemVolume()
        let bluetooth = BluetoothMonitor()
        let power = PowerMonitor()
        let microphone = MicrophoneMonitor()
        let spectrum = AudioSpectrumTap()
        let lyrics = LyricsService()
        let tray = TrayStore()

        init() {
            model.geometry.notchSize = SnapshotRenders.notch
            model.geometry.hasNotch = true
        }

        func play(_ title: String = "A Song With A Fairly Long Title That Scrolls Along", duration: Double = 245) {
            let line = #"{"album":"","artist":"Fleetwood Example","bundle":"com.apple.Music","duration":\#(duration),"elapsed":83,"playing":true,"rate":1,"timestamp":\#(Date().timeIntervalSince1970),"title":"\#(title)"}"#
            media.debugShow(NowPlayingReport(line: line)!)
            model.hasTrack = true
            model.hasTimeline = duration > 0
        }

        func stop() {
            media.debugShow(NowPlayingReport(line: #"{"empty":true,"playing":false}"#)!)
            model.hasTrack = false
        }

        func stash(_ count: Int) {
            for i in 0..<count {
                tray.stash(ShareParcel(kind: .link, items: [URL(string: "https://example\(i).com")!]))
            }
            model.hasTrayItems = true
        }
    }

    private func island(_ setUp: (Services) -> Void) -> some View {
        let s = Services()
        setUp(s)
        return ZStack(alignment: .top) {
            Color(white: 0.35)
            IslandView()
            UnevenRoundedRectangle(bottomLeadingRadius: 9, bottomTrailingRadius: 9, style: .continuous)
                .fill(Color.red.opacity(0.35))
                .frame(width: Self.notch.width, height: Self.notch.height)
        }
        .environment(s.model).environment(s.media).environment(s.volume).environment(s.bluetooth)
        .environment(s.power).environment(s.microphone).environment(s.spectrum).environment(s.lyrics)
        .environment(s.tray).environment(AppSettings.shared).environment(Updater.shared)
    }

    @Test(.enabled(if: directory != nil))
    func snapshots() throws {
        let out = URL(fileURLWithPath: try #require(Self.directory))
        let language = AppSettings.shared.language
        defer { AppSettings.shared.language = language }

        let open = CGSize(width: 520, height: 200), bar = CGSize(width: 520, height: 60)
        let airPods = BluetoothDevice(id: "a", name: "AirPods Pro", symbol: "airpods.pro", battery: BluetoothBattery(left: 88, right: 92, caseLevel: 100))
        let banners: [(String, IslandBanner)] = [
            ("volume", .level(LevelHUD(kind: .volume, value: 0.55))), ("airpods", .device(airPods, connected: true)),
            ("low-power-on", .power(.lowPowerMode(true))), ("low-power-off", .power(.lowPowerMode(false))),
            ("mic-muted", .mic(muted: true)), ("update", .update(version: "1.2.0")), ("accessibility", .accessibilityLost),
            ("route", .route(AudioRoute(name: "LG UltraFine Display Audio", symbol: "display", isPersonal: false))),
            ("airdrop", .airDrop(.sending(label: "Quarterly design review.pdf"))),
        ]

        for (code, language) in [("zh", AppLanguage.chinese), ("en", .english)] {
            AppSettings.shared.language = language
            let sheet = Sheet()
            sheet.add("\(code)-player", open, island { $0.play(); $0.model.isExpanded = true })
            sheet.add("\(code)-player-stream", open, island { $0.play("Live Stream", duration: 0); $0.model.isExpanded = true })
            sheet.add("\(code)-player-tray", open, island { $0.play(); $0.stash(7); $0.model.isExpanded = true })
            sheet.add("\(code)-quiet", open, island { $0.model.isExpanded = true })
            sheet.add("\(code)-quiet-last-played", open, island { $0.play(); $0.stop(); $0.model.isExpanded = true })
            sheet.add("\(code)-tray", open, island { $0.stash(7); $0.model.isExpanded = true })
            sheet.add("\(code)-tray-undo", open, island { $0.stash(7); $0.tray.clearWithUndo(); $0.model.isExpanded = true })
            sheet.add("\(code)-drop", open, island {
                $0.model.drop = DropSession(icons: [], label: "Quarterly design review.pdf", count: 1, target: .airDrop)
            })
            sheet.add("\(code)-live-mic", bar, island { $0.model.live = LiveActivity(leading: .mic(muted: false), trailing: .mic(muted: false), micActive: true) })
            for (name, banner) in banners {
                sheet.add("\(code)-banner-\(name)", bar, island { $0.model.banner = banner })
            }
            for page in OnboardingView.Page.allCases {
                sheet.add("\(code)-guide-\(page)", CGSize(width: 540, height: 500), dark: false,
                          OnboardingView(startingAt: page, finish: {}).environment(AppSettings.shared)
                              .environment(OnboardingCoach()).environment(AudioSpectrumTap()))
            }
            for tab in SettingsTab.allCases {
                sheet.add("\(code)-settings-\(tab)", CGSize(width: SettingsTab.pageWidth, height: tab.pageHeight), dark: false,
                          SettingsPane(tab: tab).environment(AppSettings.shared).environment(Updater.shared)
                              .environment(AudioSpectrumTap()).environment(NowPlayingService()))
            }
            try sheet.write(to: out)
        }
    }
}

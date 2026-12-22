import AppKit
import Carbon.HIToolbox
import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import Ledge

struct LevelStepTests {
    @Test func coarseStepsAreSixteenths() {
        #expect(LevelStep.next(from: 0.5, up: true, fine: false) == 0.5625)
        #expect(LevelStep.next(from: 0.5, up: false, fine: false) == 0.4375)
    }

    @Test func fineStepsAreSixtyFourths() {
        #expect(LevelStep.next(from: 0.5, up: true, fine: true) == 0.515625)
    }

    @Test func snapsToTheGridAndStaysInRange() {
        #expect(LevelStep.next(from: 0.53, up: true, fine: false) == 0.5625)
        #expect(LevelStep.next(from: 1, up: true, fine: false) == 1)
        #expect(LevelStep.next(from: 0, up: false, fine: false) == 0)
    }
}

struct PowerEventTests {
    private func battery(_ level: Int, pluggedIn: Bool = false, charged: Bool = false) -> BatteryState {
        BatteryState(level: level, isPluggedIn: pluggedIn, isCharging: pluggedIn && !charged, isCharged: charged, minutesToFull: nil, minutesToEmpty: nil)
    }

    @Test func plugAndUnplug() {
        #expect(PowerEvent.between(battery(50), battery(50, pluggedIn: true)) == .pluggedIn)
        #expect(PowerEvent.between(battery(50, pluggedIn: true), battery(50)) == .unplugged)
    }

    @Test func lowBatteryOnlyWhenCrossingAThreshold() {
        #expect(PowerEvent.between(battery(21), battery(20)) == .low)
        #expect(PowerEvent.between(battery(20), battery(19)) == nil)
        #expect(PowerEvent.between(battery(11), battery(10)) == .low)
        #expect(PowerEvent.between(battery(25, pluggedIn: true), battery(20, pluggedIn: true)) == nil)
    }

    @Test func fullyCharged() {
        #expect(PowerEvent.between(battery(99, pluggedIn: true), battery(100, pluggedIn: true, charged: true)) == .charged)
        #expect(PowerEvent.between(battery(100, pluggedIn: true, charged: true), battery(100, pluggedIn: true, charged: true)) == nil)
    }
}

struct NowPlayingReportTests {
    @Test func decodesATrack() throws {
        let line = #"{"album":"Album","artist":"Artist","bundle":"com.apple.Music","duration":180,"elapsed":12.5,"pid":42,"playing":true,"rate":1,"timestamp":1793339697,"title":"Song"}"#
        let report = try #require(NowPlayingReport(line: line))
        #expect(report.track == MediaTrack(title: "Song", artist: "Artist", album: "Album", duration: 180))
        #expect(report.isPlaying)
        #expect(report.elapsed == 12.5)
        #expect(report.bundleID == "com.apple.Music")
        #expect(report.timestamp == Date(timeIntervalSince1970: 1793339697))
        guard case .unchanged = report.artwork else {
            Issue.record("a report without an artwork field keeps the old artwork")
            return
        }
    }

    @Test func emptyReportMeansNothingIsPlaying() throws {
        let report = try #require(NowPlayingReport(line: #"{"empty":true,"playing":false}"#))
        #expect(report.track == nil)
        #expect(!report.isPlaying)
    }

    @Test func emptyArtworkRemovesIt() throws {
        let report = try #require(NowPlayingReport(line: #"{"artwork":"","artist":"A","playing":true,"title":"T"}"#))
        guard case .removed = report.artwork else {
            Issue.record("expected the artwork to be removed")
            return
        }
    }

    @Test func artworkCarriesItsAccent() throws {
        let png = try #require(Self.solidPNG(red: 0.9, green: 0.1, blue: 0.1))
        let line = #"{"artwork":"\#(png.base64EncodedString())","artist":"A","playing":true,"title":"T"}"#
        let report = try #require(NowPlayingReport(line: line))
        guard case .replaced(let data, let accent?) = report.artwork else {
            Issue.record("expected new artwork with an accent color")
            return
        }
        #expect(data == png)
        #expect(accent.red > 0.8 && accent.green < 0.4 && accent.blue < 0.4)
        #expect(accent.hsb.brightness >= 0.86)
    }

    @Test func rejectsGarbage() {
        #expect(NowPlayingReport(line: "not json") == nil)
    }

    private static func solidPNG(red: Double, green: Double, blue: Double) -> Data? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.setFillColor(CGColor(srgbRed: red, green: green, blue: blue, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        guard let image = context.makeImage() else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }
}

struct IslandModelTests {
    @Test func bluetoothBatteryReportsTheLowerEarbud() {
        #expect(BluetoothBattery(left: 80, right: 65).main == 65)
        #expect(BluetoothBattery(single: 40).main == 40)
        #expect(BluetoothBattery(caseLevel: 90).main == nil)
        #expect(!BluetoothBattery(caseLevel: 90).isEmpty)
    }

    @Test func colorsSurviveTheRoundTrip() {
        let color = RGB(hue: 0.6, saturation: 0.5, brightness: 0.8)
        let hsb = color.hsb
        #expect(abs(hsb.hue - 0.6) < 0.001)
        #expect(abs(hsb.saturation - 0.5) < 0.001)
        #expect(abs(hsb.brightness - 0.8) < 0.001)
    }

    @Test func statesGrowOutOfTheNotch() {
        let model = IslandModel(geometry: NotchGeometry(screen: nil))
        let notch = model.geometry.notchSize
        let idle = model.layout(for: .idle, hovering: false)
        let live = model.layout(for: .live(LiveActivity(leading: .artwork, trailing: .equalizer)), hovering: false)
        let track = model.layout(for: .banner(.track), hovering: false)
        model.hasTrack = true
        let expanded = model.layout(for: .expanded, hovering: false)
        #expect(idle.width == notch.width && idle.height == notch.height)
        #expect(idle.isHidden)
        #expect(idle.rimOpacity == 0)
        #expect(live.height == notch.height && live.width > notch.width)
        #expect(track.height > live.height)
        #expect(expanded.height > track.height)
        #expect(expanded.rimOpacity == 1.0)
        #expect(model.windowSize.width > expanded.width && model.windowSize.height > expanded.height)
    }

    @Test func liveLyricsExtendsLiveHeightCleanly() {
        let model = IslandModel(geometry: NotchGeometry(screen: nil))
        let live = LiveActivity(leading: .artwork, trailing: .equalizer)
        let plain = model.layout(for: .live(live), hovering: false)
        model.showsLiveLyrics = true
        let withLyrics = model.layout(for: .live(live), hovering: false)
        #expect(withLyrics.height == plain.height + IslandModel.lyricDrop)
        #expect(withLyrics.width > plain.width)
    }

    @Test func gestureExpandInterpolatesSmoothlyBetweenRestAndExpanded() {
        let model = IslandModel(geometry: NotchGeometry(screen: nil))
        model.hasTrack = true
        let rest = model.layout(for: .idle, hovering: false)
        let open = model.layout(for: .expanded, hovering: false)
        model.gestureExpand = 0.5
        let mid = model.layout
        #expect(mid.height > rest.height && mid.height < open.height)
        #expect(mid.width > rest.width && mid.width < open.width)
        #expect(model.effectiveExpandProgress == 0.5)
    }

    @Test func edgeStretchExpandsBannerAndFitsWindow() {
        let model = IslandModel(geometry: NotchGeometry(screen: nil))
        let base = model.layout(for: .banner(.level(LevelHUD(kind: .volume, value: 1))), hovering: false)
        model.edgeStretch = 6
        let stretched = model.layout(for: .banner(.level(LevelHUD(kind: .volume, value: 1))), hovering: false)
        #expect(stretched.width > base.width)
        #expect(model.windowSize.width > stretched.width)
    }
}

struct BannerWidthTests {
    @Test func wingsFollowTheirContentUpToALimit() {
        let short = IslandModel.bannerWing(forContent: 60)
        let long = IslandModel.bannerWing(forContent: 107.2)
        #expect(short == 60 + IslandMetrics.bannerInset + IslandMetrics.notchClearance)
        #expect(long == 108 + IslandMetrics.bannerInset + IslandMetrics.notchClearance)
        #expect(IslandModel.bannerWing(forContent: 900) == IslandModel.maxBannerWing)
    }

    @Test func theWidestBannerFitsTheWindow() {
        let model = IslandModel(geometry: NotchGeometry(screen: nil))
        model.bannerWing = IslandModel.maxBannerWing
        model.edgeStretch = 7
        #expect(model.windowSize.width > model.layout(for: .banner(.mic(muted: true)), hovering: false).width)
    }
}

struct PlayerHeightTests {
    @Test func aStreamWithoutALengthHasNoEmptyRow() {
        let model = IslandModel(geometry: NotchGeometry(screen: nil))
        model.hasTrack = true
        let song = model.layout(for: .expanded, hovering: false)
        model.hasTimeline = false
        let stream = model.layout(for: .expanded, hovering: false)
        #expect(song.height - stream.height == IslandMetrics.Player.rowSpacing + IslandMetrics.Player.progress)
        model.hasTimeline = true
        model.showsLiveLyrics = true
        #expect(model.windowSize.height > model.layout(for: .expanded, hovering: false).height)
    }
}

struct HoverRulesTests {
    private let model = IslandModel(geometry: NotchGeometry(screen: nil))

    @Test func hoveringNeverTakesAButtonAway() {
        #expect(model.opensOnHover)
        model.banner = .track
        #expect(model.opensOnHover)
        for banner in [IslandBanner.update(version: "2.0"), .accessibilityLost, .level(LevelHUD(kind: .volume, value: 0.5))] {
            model.banner = banner
            #expect(!model.opensOnHover)
        }
    }

    @Test func clickingABannerDoesWhatItOffers() {
        var opened = 0, acted = 0
        model.expandHandler = { opened += 1 }
        model.bannerActionHandler = { acted += 1 }
        model.clicked()
        model.banner = .track
        model.clicked()
        #expect(opened == 2 && acted == 0)
        model.banner = .update(version: "2.0")
        model.clicked()
        #expect(opened == 2 && acted == 1)
    }
}

/// The real controller, steered by a made-up pointer. Everything that reaches outside Ledge (media
/// keys, Bluetooth, the microphone, now playing) is switched off first.
@MainActor
@Suite(.serialized)
struct IslandControllerTests {
    private static let quiet = [Pref.islandLevels, Pref.islandDevices, Pref.islandNowPlaying, Pref.islandMicMonitor,
                                Pref.islandBattery, Pref.islandAirDrop, Pref.islandAvoidFullScreen, Pref.islandHaptics]

    private func withIsland(_ body: (IslandController, _ over: NSPoint, _ away: NSPoint) async throws -> Void) async rethrows {
        let defaults = UserDefaults.standard
        Self.quiet.forEach { defaults.set(false, forKey: $0) }
        defaults.set(true, forKey: Pref.islandHoverToExpand)
        let announced = defaults.string(forKey: Pref.announcedUpdateVersion)
        let island = IslandController()
        defer {
            island.shutdown()
            (Self.quiet + [Pref.islandHoverToExpand]).forEach { defaults.removeObject(forKey: $0) }
            defaults.set(announced, forKey: Pref.announcedUpdateVersion)
        }
        let screen = island.model.geometry.screenFrame
        let over = NSPoint(x: screen.midX, y: screen.maxY - 6)
        let away = NSPoint(x: screen.midX, y: screen.midY)
        island.pressedButtons = { 0 }
        island.pointerLocation = { away }
        island.refreshPointer()
        try await body(island, over, away)
    }

    @Test func hoveringOpensAndLeavingCloses() async throws {
        try await withIsland { island, over, away in
            island.pointerLocation = { over }
            island.refreshPointer(byMoving: true)
            try await Task.sleep(for: .milliseconds(400))
            #expect(island.model.isExpanded)
            island.pointerLocation = { away }
            island.refreshPointer(byMoving: true)
            try await Task.sleep(for: .milliseconds(500))
            #expect(!island.model.isExpanded)
        }
    }

    @Test func theUpdateBannerStaysUnderThePointerAndItsButtonWorks() async throws {
        try await withIsland { island, over, _ in
            var openedTab: SettingsTab?
            island.onOpenSettings = { openedTab = $0 }
            island.announceUpdate(AppRelease(version: "99.\(Int.random(in: 0...9999)).0", notes: "", pageURL: URL(string: "https://example.com")!,
                                             archiveURL: URL(string: "https://example.com/a.zip")!, signatureURL: URL(string: "https://example.com/a.sig")!))
            #expect(island.model.banner?.kind == .update)
            island.pointerLocation = { over }
            island.refreshPointer(byMoving: true)
            try await Task.sleep(for: .milliseconds(400))
            #expect(!island.model.isExpanded)
            #expect(island.model.banner?.kind == .update)
            island.model.clicked()
            #expect(openedTab == .general)
            #expect(island.model.banner == nil)
        }
    }

    @Test func draggingABarHoldsTheIslandUntilItIsLetGo() async throws {
        try await withIsland { island, over, away in
            island.pointerLocation = { over }
            island.refreshPointer(byMoving: true)
            island.expand()
            island.model.isAdjusting = true
            island.pressedButtons = { 1 }
            island.pointerLocation = { away }
            try await Task.sleep(for: .milliseconds(600))
            #expect(island.model.isExpanded)
            // The bar vanished without reporting the end; the raised button settles it.
            island.pressedButtons = { 0 }
            try await Task.sleep(for: .milliseconds(600))
            #expect(!island.model.isExpanded)
        }
    }
}

struct DeviceNameTests {
    @Test func namesKeepTheModelOnly() {
        #expect(DeviceSymbol.shortName("Alice's AirPods Pro") == "AirPods Pro")
        #expect(DeviceSymbol.shortName("MacBook Air扬声器") == "MacBook Air")
        #expect(DeviceSymbol.shortName("MacBook Pro Speakers") == "MacBook Pro")
        #expect(DeviceSymbol.shortName("Magic Keyboard with Touch ID") == "Magic Keyboard")
        #expect(DeviceSymbol.shortName("Room with a View") == "Room with a View")
        #expect(DeviceSymbol.shortName("Sonos Era 100") == "Sonos Era 100")
    }
}

@MainActor
struct LastPlayedTests {
    @Test func theLastTrackIsRememberedOnlyOnceItStops() throws {
        let media = NowPlayingService()
        let playing = #"{"artist":"A","bundle":"com.apple.Music","playing":true,"title":"T"}"#
        media.debugShow(try #require(NowPlayingReport(line: playing)))
        #expect(media.lastPlayed == nil)
        media.debugShow(try #require(NowPlayingReport(line: #"{"empty":true,"playing":false}"#)))
        #expect(media.lastPlayed?.track.title == "T")
        #expect(media.lastPlayed?.bundleID == "com.apple.Music")
        media.stop()
        #expect(media.lastPlayed == nil)
    }
}

struct PointerVelocityTests {
    @Test func distinguishesFastSweepFromSlowHover() {
        var tracker = PointerVelocity()
        _ = tracker.sample(point: CGPoint(x: 0, y: 0), at: 1.0)
        let fast = tracker.sample(point: CGPoint(x: 120, y: 0), at: 1.1)
        #expect(fast > PointerVelocity.fastThreshold)

        tracker.reset()
        _ = tracker.sample(point: CGPoint(x: 0, y: 0), at: 2.0)
        let slow = tracker.sample(point: CGPoint(x: 10, y: 0), at: 2.1)
        #expect(slow < PointerVelocity.slowThreshold)
    }
}

struct LyricsParserTests {
    @Test func parsesStandardAndMultiTimestampLRC() {
        let lrc = """
        [ti:Demo]
        [00:10.50] First line
        [00:15.25][00:30.00] Chorus line
        [00:20.00]
        """
        let lines = LyricsService.parseLRC(lrc)
        #expect(lines.count == 4)
        #expect(lines[0] == LyricLine(time: 10.5, text: "First line"))
        #expect(lines[1] == LyricLine(time: 15.25, text: "Chorus line"))
        #expect(lines[2] == LyricLine(time: 20.0, text: ""))
        #expect(lines[3] == LyricLine(time: 30.0, text: "Chorus line"))

        #expect(LyricsService.line(in: lines, at: 5.0) == nil)
        #expect(LyricsService.line(in: lines, at: 12.0)?.text == "First line")
        #expect(LyricsService.line(in: lines, at: 16.0)?.text == "Chorus line")
        // Instrumental/empty line hides cleanly.
        #expect(LyricsService.line(in: lines, at: 22.0) == nil)
        #expect(LyricsService.line(in: lines, at: 31.0)?.text == "Chorus line")
    }
}

@MainActor
struct AirDropAndTrayTests {
    private func board(_ fill: (NSPasteboard) -> Void) -> NSPasteboard {
        let board = NSPasteboard(name: .init("ledge.test.\(UUID().uuidString)"))
        board.clearContents()
        fill(board)
        return board
    }

    @Test func filesComeFirst() {
        let urls = [URL(fileURLWithPath: "/tmp/a.png"), URL(fileURLWithPath: "/tmp/b.pdf")]
        let parcel = ShareParcel.read(board { $0.writeObjects(urls as [NSURL]) })
        #expect(parcel?.kind == .files)
        #expect(parcel?.count == 2)
        #expect(parcel?.label == tr("2 个文件", "2 files"))
    }

    @Test func aLinkIsNamedForItsSite() {
        let parcel = ShareParcel.read(board { $0.writeObjects([URL(string: "https://www.apple.com/airdrop")! as NSURL]) })
        #expect(parcel?.kind == .link)
        #expect(parcel?.label == "apple.com")
    }

    @Test func copiedAddressesCountButWordsDont() {
        let address = board { $0.setString("  https://github.com/fancyecho \n", forType: .string) }
        #expect(ShareParcel.read(address) == nil)
        #expect(ShareParcel.read(address, readingAddresses: true)?.kind == .link)
        let words = board { $0.setString("see you at nine", forType: .string) }
        #expect(ShareParcel.read(words, readingAddresses: true) == nil)
    }

    @Test func dualDropZoneDistinguishesTrayAndAirDropAndFitsWindow() {
        let model = IslandModel(geometry: NotchGeometry(screen: nil))
        let resting = model.layout(for: .drop, hovering: false)
        model.drop = DropSession(icons: [], label: "a.png", count: 1, target: .tray)
        let trayTarget = model.layout(for: .drop, hovering: false)
        #expect(model.state == .drop)
        #expect(model.drop?.isTargeted == true)
        #expect(trayTarget.width > resting.width)
        #expect(model.windowSize.width > trayTarget.width)
    }

    @Test func trayStoreStashesDeduplicatesAndCapsItems() {
        let store = TrayStore()
        let link = ShareParcel(kind: .link, items: [URL(string: "https://apple.com")!])
        store.stash(link)
        #expect(store.items.count == 1)
        #expect(store.items[0].title == "apple.com")

        for i in 0..<10 {
            let url = URL(fileURLWithPath: "/tmp/ledge-file-\(i).txt")
            store.stash(ShareParcel(kind: .files, items: [url], fileURLs: [url]))
        }
        #expect(store.items.count == TrayStore.maxItems)
        store.clearAll()
        #expect(store.isEmpty)
    }
}

struct BannerQueueTests {
    private let lowBattery = IslandBanner.power(.low)
    private let charging = IslandBanner.power(.pluggedIn)
    private let volume = IslandBanner.level(LevelHUD(kind: .volume, value: 0.5))

    @Test func urgentBannersShowAtOnceAndMinorOnesWait() {
        let queue = BannerQueue()
        #expect(queue.decide(incoming: .track, current: nil) == .show)
        #expect(queue.decide(incoming: volume, current: lowBattery) == .show)
        #expect(queue.decide(incoming: .track, current: lowBattery) == .wait)
        #expect(queue.decide(incoming: .route(.speakers), current: charging) == .wait)
        #expect(queue.decide(incoming: lowBattery, current: .track) == .show)
    }

    @Test func sameKindUpdatesInPlace() {
        let queue = BannerQueue()
        #expect(queue.decide(incoming: volume, current: .level(LevelHUD(kind: .volume, value: 0.2))) == .update)
        #expect(queue.decide(incoming: charging, current: lowBattery) == .update)
    }

    @Test func mostImportantFreshBannerComesNextAndStaleOnesAreDropped() {
        var queue = BannerQueue()
        queue.enqueue(.track, seconds: 3, at: 0)
        queue.enqueue(.device(BluetoothDevice(id: "a", name: "AirPods", symbol: "airpods", battery: BluetoothBattery(single: 80)), connected: true), seconds: 3, at: 0)
        queue.enqueue(.update(version: "1.1"), seconds: 6, at: 0)
        let first = queue.next(at: 1)
        #expect(first?.banner.kind == .device)
        // The track change is five seconds old by now: no longer news.
        let second = queue.next(at: 5)
        #expect(second?.banner.kind == .update)
        let none = queue.next(at: 5)
        #expect(none == nil)
    }

    @Test func aNewerBannerOfTheSameKindReplacesTheQueuedOne() {
        var queue = BannerQueue()
        queue.enqueue(.tray(count: 1), seconds: 2, at: 0)
        queue.enqueue(.tray(count: 3), seconds: 2, at: 0.5)
        #expect(queue.waiting.count == 1)
        let next = queue.next(at: 1)
        #expect(next?.banner == .tray(count: 3))
    }

    @Test func onlyImportantBannersResumeAfterBeingDisplaced() {
        #expect(BannerQueue.shouldResume(lowBattery, remaining: 2))
        #expect(!BannerQueue.shouldResume(lowBattery, remaining: 0.3))
        #expect(!BannerQueue.shouldResume(.track, remaining: 2))
        #expect(!BannerQueue.shouldResume(volume, remaining: 2))
    }
}

struct SwipeGestureTests {
    @Test func commitsToAnAxisAfterTheSlop() {
        var swipe = SwipeGesture(startedExpanded: false)
        let settledEarly = swipe.add(dx: 1, dy: 2)
        #expect(!settledEarly)
        #expect(swipe.axis == .undecided)
        let settled = swipe.add(dx: 1, dy: 6)
        #expect(settled)
        #expect(swipe.axis == .vertical)

        var sideways = SwipeGesture(startedExpanded: false)
        sideways.add(dx: -8, dy: 2)
        #expect(sideways.axis == .horizontal)
    }

    @Test func pullingDownOpensPastTheThresholdAndRubberBandsBeyond() {
        var swipe = SwipeGesture(startedExpanded: false)
        swipe.add(dx: 0, dy: 20)
        #expect(!swipe.endsOpen(cancelled: false) || swipe.releaseVelocity > SwipeGesture.flickVelocity)
        swipe.add(dx: 0, dy: 14)
        #expect(swipe.expandProgress == 0.5)
        #expect(swipe.crossesThreshold)
        swipe.add(dx: 0, dy: 200)
        #expect(swipe.expandProgress > 1 && swipe.expandProgress < 1.12)
        #expect(swipe.endsOpen(cancelled: false))
        #expect(!swipe.endsOpen(cancelled: true))
    }

    @Test func aQuickFlickDecidesOnItsOwn() {
        var swipe = SwipeGesture(startedExpanded: true)
        swipe.add(dx: 0, dy: -4)
        swipe.add(dx: 0, dy: -24)
        #expect(swipe.expandProgress > 0.58)
        #expect(!swipe.endsOpen(cancelled: false))
    }

    @Test func sidewaysSkipArmsAndStaysBounded() {
        var swipe = SwipeGesture(startedExpanded: false)
        swipe.add(dx: -30, dy: 0)
        #expect(!swipe.isSkipArmed)
        swipe.add(dx: -20, dy: 0)
        #expect(swipe.isSkipArmed && swipe.skipProgress < 0)
        swipe.add(dx: -500, dy: 0)
        #expect(swipe.skipProgress > -1.18)
    }
}

@MainActor
struct TrayPersistenceTests {
    private func temporaryDirectory() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ledge-tray-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func image() -> NSImage {
        let image = NSImage(size: NSSize(width: 4, height: 4))
        image.lockFocus()
        NSColor.red.setFill()
        NSRect(x: 0, y: 0, width: 4, height: 4).fill()
        image.unlockFocus()
        return image
    }

    @Test func survivesARestartAndDropsFilesThatAreGone() throws {
        let dir = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("note.txt")
        try Data("hi".utf8).write(to: file)

        let store = TrayStore(directory: dir)
        store.stash(ShareParcel(kind: .link, items: [URL(string: "https://apple.com")!]))
        store.stash(ShareParcel(kind: .files, items: [file], fileURLs: [file]))
        store.stash(ShareParcel(kind: .image, items: [image()]))
        #expect(store.items.count == 3)

        let reopened = TrayStore(directory: dir)
        #expect(reopened.items.map(\.title) == store.items.map(\.title))
        let savedImage = try #require(reopened.items.first { $0.kind == .image })
        #expect(FileManager.default.fileExists(atPath: savedImage.url.path))

        try FileManager.default.removeItem(at: file)
        #expect(TrayStore(directory: dir).items.count == 2)
    }

    @Test func clearCanBeUndoneAndOnlyClearAllDeletesImages() throws {
        let dir = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = TrayStore(directory: dir)
        store.stash(ShareParcel(kind: .image, items: [image()]))
        let saved = try #require(store.items.first).url

        store.clearWithUndo()
        #expect(store.isEmpty && store.showsShelf)
        #expect(FileManager.default.fileExists(atPath: saved.path))
        store.undoClear()
        #expect(store.items.count == 1 && store.recentlyCleared == nil)

        store.clearAll()
        #expect(!store.showsShelf)
        #expect(!FileManager.default.fileExists(atPath: saved.path))
    }

    @Test func imagesLeftFromAnInterruptedClearAreCleanedUp() throws {
        let dir = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = TrayStore(directory: dir)
        store.stash(ShareParcel(kind: .image, items: [image()]))
        let saved = try #require(store.items.first).url
        store.clearWithUndo()
        // Quit inside the undo window: the next launch finds the image unreferenced.
        _ = TrayStore(directory: dir)
        #expect(!FileManager.default.fileExists(atPath: saved.path))
    }
}

struct SmallRulesTests {
    @Test func optionOnlyShortcutsAreFlagged() {
        #expect(HotKeyCombo.islandLegacy.takesOverTyping)
        #expect(!HotKeyCombo.islandStandard.takesOverTyping)
        #expect(HotKeyCombo(keyCode: UInt32(kVK_ANSI_C), modifiers: UInt32(optionKey | shiftKey)).takesOverTyping)
        #expect(!HotKeyCombo(keyCode: UInt32(kVK_F5), modifiers: UInt32(optionKey)).takesOverTyping)
        #expect(!HotKeyCombo(keyCode: UInt32(kVK_ANSI_C), modifiers: UInt32(cmdKey | optionKey)).takesOverTyping)
    }

    /// WCAG relative-luminance contrast of white at `opacity` over black.
    private func contrastOnBlack(_ opacity: Double) -> Double {
        let channel = opacity <= 0.04045 ? opacity / 12.92 : pow((opacity + 0.055) / 1.055, 2.4)
        return (channel + 0.05) / 0.05
    }

    @Test func everyTextLevelClearsAA() {
        for level in [Ink.Level.primary, .secondary, .tertiary, .quaternary] {
            for increased in [false, true] {
                #expect(contrastOnBlack(Ink(level: level).opacity(increasedContrast: increased)) >= 4.5)
            }
        }
    }

    @Test func versionsCompareNumerically() {
        #expect(Updater.isVersion("1.10.0", newerThan: "1.9.3"))
        #expect(Updater.isVersion("1.0.1", newerThan: "1.0"))
        #expect(!Updater.isVersion("1.0", newerThan: "1.0.0"))
    }

    @Test func releaseNotesLoseTheirMarkdownMarkers() {
        let text = String(ReleaseNotes.attributed("## Highlights\n- **Fast** start\nPlain").characters)
        #expect(text == "Highlights\n•  Fast start\nPlain")
    }
}

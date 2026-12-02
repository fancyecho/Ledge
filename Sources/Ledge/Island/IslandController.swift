import AppKit
import SwiftUI

/// Which parts of the island are switched on (Settings › Island).
struct IslandPreferences: Equatable {
    var hoverToExpand: Bool
    var levels: Bool
    var nowPlaying: Bool
    var devices: Bool
    var battery: Bool
    var haptics: Bool
    var airDrop: Bool
    var avoidFullScreen: Bool
    var micMonitor: Bool
    var realTimeSpectrum: Bool
    var lyrics: Bool

    static var current: IslandPreferences {
        let defaults = UserDefaults.standard
        return IslandPreferences(
            hoverToExpand: defaults.bool(forKey: Pref.islandHoverToExpand),
            levels: defaults.bool(forKey: Pref.islandLevels),
            nowPlaying: defaults.bool(forKey: Pref.islandNowPlaying),
            devices: defaults.bool(forKey: Pref.islandDevices),
            battery: defaults.bool(forKey: Pref.islandBattery),
            haptics: defaults.bool(forKey: Pref.islandHaptics),
            airDrop: defaults.bool(forKey: Pref.islandAirDrop),
            avoidFullScreen: defaults.bool(forKey: Pref.islandAvoidFullScreen),
            micMonitor: defaults.bool(forKey: Pref.islandMicMonitor),
            realTimeSpectrum: defaults.bool(forKey: Pref.islandRealTimeSpectrum),
            lyrics: defaults.bool(forKey: Pref.islandLyrics)
        )
    }
}

/// Runs the notch island: owns its window, system monitors, gesture-driven morphing, and state machine.
final class IslandController {
    // Alcove-calibrated mass/stiffness/damping springs; gracefully soften when Reduce Motion is enabled.
    static var open: Animation {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            ? .easeOut(duration: 0.18)
            : .interpolatingSpring(mass: 0.9, stiffness: 360, damping: 27)
    }
    static var close: Animation {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            ? .easeInOut(duration: 0.16)
            : .interpolatingSpring(mass: 0.85, stiffness: 420, damping: 35)
    }
    static var hover: Animation {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            ? .easeOut(duration: 0.14)
            : .interpolatingSpring(mass: 0.75, stiffness: 420, damping: 28)
    }
    static var stretch: Animation {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            ? .easeOut(duration: 0.16)
            : .interpolatingSpring(mass: 0.7, stiffness: 440, damping: 24)
    }
    static func gestureRelease(velocity: CGFloat) -> Animation {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            ? .easeOut(duration: 0.18)
            : .interpolatingSpring(mass: 0.9, stiffness: 360, damping: 27, initialVelocity: Double(max(-12, min(12, velocity))))
    }

    static let pauseLinger: TimeInterval = 20

    let model: IslandModel
    let volume = SystemVolume()
    let brightness = DisplayBrightness()
    let keyboardLight = KeyboardBacklight()
    let media = NowPlayingService()
    let bluetooth = BluetoothMonitor()
    let power = PowerMonitor()
    let microphone = MicrophoneMonitor()
    let fullScreen = FullScreenMonitor()
    let spectrum = AudioSpectrumTap()
    let lyrics = LyricsService()
    let tray = TrayStore()
    var onOpenSettings: ((SettingsTab) -> Void)?

    private let panel = IslandPanel()
    private let keyTap = MediaKeyTap()
    private let dragWatcher = DragWatcher()
    private let airDrop = AirDropSender()
    private var notchSpace: NotchSpace?
    private var lockObservers: [NSObjectProtocol] = []
    private var ownMenuOpen = false
    private var swipeMonitor: Any?

    // Continuous trackpad gesture state
    private enum GestureAxis { case undecided, vertical, horizontal }
    private var isSwipingIsland = false
    private var gestureAxis: GestureAxis = .undecided
    private var gestureStartExpanded = false
    private var swipeTravel = CGSize.zero
    private var lastVerticalDelta: CGFloat = 0
    private var gestureDetentFired = false
    private var wheelQuietUntil = Date.distantPast

    private var unlockTask: Task<Void, Never>?
    private var isUnlocking = false
    private var stretchTask: Task<Void, Never>?
    private var pointerVelocity = PointerVelocity()
    private var awaitingHoverSlowdown = false

    private var preferences = IslandPreferences.current
    private var observers: [NSObjectProtocol] = []
    private var mouseMonitors: [Any] = []
    private var keyMonitor: Any?
    private var dwellTask: Task<Void, Never>?
    private var collapseTask: Task<Void, Never>?
    private var watchTask: Task<Void, Never>?
    private var bannerTask: Task<Void, Never>?
    private var inlineTask: Task<Void, Never>?
    private var routeTask: Task<Void, Never>?
    private var lingerTask: Task<Void, Never>?
    private var trustTask: Task<Void, Never>?
    private var dropTask: Task<Void, Never>?
    private var pausedAt: Date?
    private var feedbackSound: NSSound?

    init() {
        model = IslandModel(geometry: NotchGeometry(screen: NotchGeometry.preferredScreen()))
        let root = IslandView()
            .environment(model)
            .environment(media)
            .environment(volume)
            .environment(bluetooth)
            .environment(power)
            .environment(microphone)
            .environment(spectrum)
            .environment(lyrics)
            .environment(tray)
            .environment(AppSettings.shared)
            .environment(Updater.shared)
        let hosting = IslandHostingView(rootView: root)
        hosting.sizingOptions = []
        hosting.safeAreaRegions = []
        panel.contentView = NSView.container(for: hosting)
        panel.appearance = NSAppearance(named: .darkAqua)

        model.expandHandler = { [weak self] in self?.expand() }
        model.levelHandler = { [weak self] kind, value in self?.setLevel(kind, to: value) }
        model.levelBoundHandler = { [weak self] overtravel in self?.setEdgeStretch(overtravel) }
        model.settingsHandler = { [weak self] tab in self?.onOpenSettings?(tab) }
        model.dropHandler = { [weak self] in self?.dropped() ?? false }
        model.shareHandler = { [weak self] source in self?.share(from: source) }
        model.shareParcelHandler = { [weak self] parcel in self?.shareDirect(parcel) }
        model.micToggleHandler = { [weak self] in self?.toggleMicMute() }

        dragWatcher.onMove = { [weak self] point in self?.dragMoved(to: point) }
        dragWatcher.onEnd = { [weak self] in self?.dragEnded() }
        airDrop.onFinish = { [weak self] outcome in self?.airDropFinished(outcome) }
        airDrop.sourceFrame = { [weak self] in self?.notchFrame ?? .zero }
        volume.onChange = { [weak self] in self?.showLevel(.volume) }
        volume.onRouteChange = { [weak self] route in self?.routeChanged(route) }
        brightness.onChange = { [weak self] in self?.brightnessChanged() }
        media.onChange = { [weak self] in self?.mediaChanged() }
        media.onTrackChange = { [weak self] in self?.trackChanged() }
        bluetooth.onConnect = { [weak self] device in self?.deviceChanged(device, connected: true) }
        bluetooth.onDisconnect = { [weak self] device in self?.deviceChanged(device, connected: false) }
        power.onEvent = { [weak self] event in self?.powerChanged(event) }
        microphone.onChange = { [weak self] in self?.updateLiveActivity() }
        microphone.onMuteToggled = { [weak self] muted in self?.micMuteChanged(muted) }
        fullScreen.onChange = { [weak self] _ in self?.fullScreenChanged() }
        keyTap.handler = { [weak self] press in self?.handleKey(press) ?? false }

        placeWindow()
        panel.orderFrontRegardless()
        notchSpace = NotchSpace()
        notchSpace?.add(panel)
        volume.start()
        power.start()
        fullScreen.start { [weak self] in self?.model.geometry.screenFrame ?? .zero }
        applyPreferences(force: true)
        startPointerTracking()
        startSwipeTracking()
        observeLyricsAndTray()

        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.applyPreferences() }
        })
        observers.append(center.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.screensChanged() }
        })
        let distributed = DistributedNotificationCenter.default()
        for (name, locked) in [("com.apple.screenIsLocked", true), ("com.apple.screenIsUnlocked", false)] {
            lockObservers.append(distributed.addObserver(forName: .init(name), object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.lockChanged(locked) }
            })
        }
        observers.append(center.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.ownMenuOpen = true }
        })
        observers.append(center.addObserver(forName: NSMenu.didEndTrackingNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.ownMenuOpen = false }
        })
    }

    func shutdown() {
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers = []
        lockObservers.forEach { DistributedNotificationCenter.default().removeObserver($0) }
        lockObservers = []
        mouseMonitors.forEach { NSEvent.removeMonitor($0) }
        mouseMonitors = []
        if let swipeMonitor { NSEvent.removeMonitor(swipeMonitor) }
        swipeMonitor = nil
        removeKeyMonitor()
        keyTap.stop()
        dragWatcher.stop()
        for task in [dwellTask, collapseTask, watchTask, bannerTask, inlineTask, routeTask, lingerTask, trustTask, unlockTask, stretchTask, dropTask] {
            task?.cancel()
        }
        volume.stop()
        media.stop()
        bluetooth.stop()
        power.stop()
        microphone.stop()
        fullScreen.stop()
        spectrum.stop()
        lyrics.clear()
        tray.clearAll()
        notchSpace?.remove(panel)
        notchSpace = nil
        panel.orderOut(nil)
    }

    // MARK: - Open & close

    func expand(velocity: CGFloat = 0) {
        dwellTask?.cancel()
        collapseTask?.cancel()
        awaitingHoverSlowdown = false
        let alreadyOpen = model.isExpanded && model.gestureExpand == nil
        guard !alreadyOpen else { return }
        bannerTask?.cancel()
        bluetooth.refreshBatteries()
        Haptics.soft()
        let anim = velocity != 0 ? Self.gestureRelease(velocity: velocity) : Self.open
        withAnimation(anim) {
            model.gestureExpand = nil
            model.isExpanded = true
            model.banner = nil
        }
        refreshPointer()
        startWatching()
    }

    func toggleExpanded() {
        model.isExpanded ? collapse() : expand()
    }

    func collapse(velocity: CGFloat = 0) {
        guard model.isExpanded || model.gestureExpand != nil else { return }
        Haptics.soft()
        let anim = velocity != 0 ? Self.gestureRelease(velocity: velocity) : Self.close
        withAnimation(anim) {
            model.gestureExpand = nil
            model.isExpanded = false
            model.expandedPage = .main
            model.inlineLevel = nil
            model.edgeStretch = 0
        }
        refreshPointer()
    }

    // MARK: - Microphone mute

    func toggleMicMute() {
        Haptics.tick()
        microphone.toggleMute()
    }

    private func micMuteChanged(_ muted: Bool) {
        updateLiveActivity()
        guard !model.isExpanded else { return }
        present(.mic(muted: muted), for: .seconds(1.8))
    }

    // MARK: - Rubber-band edge stretch

    private func pulseEdge(direction: CGFloat) {
        stretchTask?.cancel()
        Haptics.tick()
        withAnimation(.interpolatingSpring(mass: 0.65, stiffness: 460, damping: 24)) {
            model.edgeStretch = direction * 5.5
        }
        stretchTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(100))
            guard let self, !Task.isCancelled else { return }
            withAnimation(Self.stretch) { self.model.edgeStretch = 0 }
        }
    }

    private func setEdgeStretch(_ value: CGFloat) {
        stretchTask?.cancel()
        let clamped = max(-7, min(7, value))
        if clamped == 0 {
            withAnimation(Self.stretch) { model.edgeStretch = 0 }
        } else {
            if abs(model.edgeStretch) < 0.5 { Haptics.tick() }
            withAnimation(.interactiveSpring(duration: 0.10)) { model.edgeStretch = clamped }
        }
    }

    // MARK: - Banners

    private func present(_ banner: IslandBanner, for duration: Duration) {
        guard !model.isExpanded, model.drop == nil else { return }
        // In full-screen avoidance mode, only let explicit user-triggered HUDs / mic mute through.
        if model.isFullScreenSuppressed, banner.kind != .level, banner.kind != .mic {
            return
        }
        if model.banner?.kind == banner.kind {
            if model.banner?.subject == banner.subject {
                model.banner = banner
            } else {
                withAnimation(.smooth(duration: 0.22)) { model.banner = banner }
            }
        } else {
            dwellTask?.cancel()
            withAnimation(Self.open) { model.banner = banner }
        }
        bannerTask?.cancel()
        bannerTask = Task { [weak self] in
            try? await Task.sleep(for: duration)
            while let self, !Task.isCancelled, self.model.isHovering {
                try? await Task.sleep(for: .milliseconds(160))
            }
            guard let self, !Task.isCancelled else { return }
            withAnimation(Self.close) {
                self.model.banner = nil
                self.model.edgeStretch = 0
            }
            self.refreshPointer()
        }
        refreshPointer()
    }

    private func showLevel(_ kind: LevelKind) {
        guard preferences.levels else { return }
        let hud = level(kind)
        guard model.isExpanded else {
            let duration = UserDefaults.standard.double(forKey: Pref.hudDuration)
            present(.level(hud), for: .seconds(duration > 0 ? duration : 1.6))
            return
        }
        if model.inlineLevel == nil {
            withAnimation(Self.open) { model.inlineLevel = hud }
        } else {
            model.inlineLevel = hud
        }
        inlineTask?.cancel()
        inlineTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.6))
            guard let self, !Task.isCancelled else { return }
            withAnimation(Self.close) {
                self.model.inlineLevel = nil
                self.model.edgeStretch = 0
            }
        }
    }

    private func level(_ kind: LevelKind) -> LevelHUD {
        switch kind {
        case .volume: LevelHUD(kind: .volume, value: volume.level, isMuted: volume.isMuted, route: bluetooth.refine(volume.route))
        case .brightness: LevelHUD(kind: .brightness, value: brightness.level)
        case .keyboard: LevelHUD(kind: .keyboard, value: keyboardLight.level)
        }
    }

    private func setLevel(_ kind: LevelKind, to value: Double) {
        switch kind {
        case .volume: volume.setLevel(value)
        case .brightness: brightness.setLevel(value)
        case .keyboard: keyboardLight.setLevel(value)
        }
        showLevel(kind)
    }

    // MARK: - System events

    private func mediaChanged() {
        lyrics.update(for: media.track, enabled: preferences.lyrics && preferences.nowPlaying)
        syncSpectrumTap()
        updateLiveActivity()
    }

    private func syncSpectrumTap() {
        let shouldRun = preferences.realTimeSpectrum && preferences.nowPlaying && media.isPlaying && !model.isFullScreenSuppressed
        if shouldRun {
            spectrum.start()
        } else if spectrum.isRunning {
            spectrum.stop()
        }
    }

    private func fullScreenChanged() {
        let suppressed = preferences.avoidFullScreen && fullScreen.isFullScreen && !model.isLocked
        guard suppressed != model.isFullScreenSuppressed else { return }
        if suppressed {
            dwellTask?.cancel()
            collapse()
        }
        withAnimation(Self.close) {
            model.isFullScreenSuppressed = suppressed
        }
        syncSpectrumTap()
        updateLiveActivity()
        refreshPointer()
    }

    private func observeLyricsAndTray() {
        withObservationTracking {
            _ = lyrics.hasLyrics
            _ = tray.items.count
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.syncLyricsAndTrayFlags()
                self.observeLyricsAndTray()
            }
        }
        syncLyricsAndTrayFlags()
    }

    private func syncLyricsAndTrayFlags() {
        let showLyrics = preferences.lyrics && preferences.nowPlaying && media.isPlaying && lyrics.hasLyrics && !model.isFullScreenSuppressed && !model.isLocked
        if model.showsLiveLyrics != showLyrics {
            withAnimation(Self.open) { model.showsLiveLyrics = showLyrics }
        }
        let hasTray = !tray.isEmpty
        if model.hasTrayItems != hasTray {
            withAnimation(Self.open) {
                model.hasTrayItems = hasTray
                if !hasTray { model.expandedPage = .main }
            }
        }
    }

    private func brightnessChanged() {
        if case .level(let hud)? = model.banner, hud.kind == .brightness {
            model.banner = .level(level(.brightness))
        }
        if model.inlineLevel?.kind == .brightness {
            model.inlineLevel = level(.brightness)
        }
    }

    private func routeChanged(_ route: AudioRoute) {
        guard preferences.devices, !route.name.isEmpty else { return }
        routeTask?.cancel()
        routeTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(900))
            guard let self, !Task.isCancelled, self.model.banner?.kind != .device else { return }
            self.present(.route(self.bluetooth.refine(route)), for: .seconds(2.4))
        }
    }

    private func deviceChanged(_ device: BluetoothDevice, connected: Bool) {
        guard preferences.devices else { return }
        let stay: Double = connected ? (device.battery.isEmpty ? 4.5 : 3.6) : 2.4
        present(.device(device, connected: connected), for: .seconds(stay))
    }

    private func powerChanged(_ event: PowerEvent) {
        guard preferences.battery else { return }
        present(.power(event), for: .seconds(2.8))
    }

    private func trackChanged() {
        guard preferences.nowPlaying, media.isPlaying, !model.isExpanded, !model.isFullScreenSuppressed else { return }
        present(.track, for: .seconds(3.0))
    }

    private func updateLiveActivity() {
        let hasTrack = preferences.nowPlaying && media.track != nil
        if model.hasTrack != hasTrack {
            withAnimation(Self.open) { model.hasTrack = hasTrack }
        }
        if media.track == nil || media.isPlaying {
            pausedAt = nil
        } else if pausedAt == nil {
            pausedAt = .now
        }
        let lingering = pausedAt.map { Date.now.timeIntervalSince($0) < Self.pauseLinger } ?? false
        let playing = hasTrack && (media.isPlaying || lingering)
        let micActive = preferences.micMonitor && microphone.isActive && !model.isLocked

        syncLyricsAndTrayFlags()

        var live = LiveActivity()
        if !model.isFullScreenSuppressed {
            if playing {
                live.leading = .artwork
                live.trailing = .equalizer
            }
            if micActive {
                live.micActive = true
                live.micMuted = microphone.isMuted
                if live.leading == nil {
                    live.leading = .mic(muted: microphone.isMuted)
                }
                if live.trailing == nil {
                    live.trailing = .mic(muted: microphone.isMuted)
                }
            }
        }
        if model.isLocked || isUnlocking {
            live.leading = isUnlocking ? .unlocked : .locked
        }

        let next = (live.leading == nil && live.trailing == nil) ? nil : live
        if next != model.live {
            withAnimation(next == nil ? Self.close : Self.open) { model.live = next }
            refreshPointer()
        }

        lingerTask?.cancel()
        if playing, let pausedAt {
            let remaining = Self.pauseLinger - Date.now.timeIntervalSince(pausedAt)
            lingerTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(max(remaining, 0) + 0.1))
                guard !Task.isCancelled else { return }
                self?.updateLiveActivity()
            }
        }
    }

    // MARK: - Keys

    private func takeOverKeys() {
        if keyTap.start() {
            removeKeyMonitor()
            return
        }
        installKeyMonitor()
        if !UserDefaults.standard.bool(forKey: Pref.islandAskedAccessibility) {
            UserDefaults.standard.set(true, forKey: Pref.islandAskedAccessibility)
            Accessibility.requestAccess()
        }
        trustTask?.cancel()
        trustTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                guard let self else { return }
                if Accessibility.isTrusted, self.keyTap.start() {
                    self.removeKeyMonitor()
                    return
                }
            }
        }
    }

    private func releaseKeys() {
        trustTask?.cancel()
        trustTask = nil
        keyTap.stop()
        removeKeyMonitor()
    }

    private func handleKey(_ press: MediaKeyPress) -> Bool {
        if press.modifiers.contains(.option) && !press.modifiers.contains(.shift) { return false }
        let fine = press.modifiers.contains([.shift, .option])
        switch press.key {
        case .volumeUp, .volumeDown:
            guard volume.canSetVolume else { return false }
            if press.isDown {
                let up = press.key == .volumeUp
                let atBound = (up && !volume.isMuted && volume.level >= 0.995) || (!up && (volume.isMuted || volume.level <= 0.005))
                volume.step(up: up, fine: fine)
                showLevel(.volume)
                if atBound { pulseEdge(direction: up ? 1 : -1) }
            } else {
                playVolumeFeedback(inverted: press.modifiers.contains(.shift))
            }
        case .mute:
            guard volume.canSetVolume else { return false }
            if press.isDown, !press.isRepeat {
                volume.toggleMute()
                showLevel(.volume)
                if volume.isSilent { pulseEdge(direction: -1) }
            }
        case .brightnessUp, .brightnessDown:
            guard brightness.isAvailable else { return false }
            if press.isDown {
                let up = press.key == .brightnessUp
                let atBound = (up && brightness.level >= 0.995) || (!up && brightness.level <= 0.005)
                brightness.step(up: up, fine: fine)
                showLevel(.brightness)
                if atBound { pulseEdge(direction: up ? 1 : -1) }
            }
        case .illuminationUp, .illuminationDown:
            guard keyboardLight.isAvailable else { return false }
            if press.isDown {
                let up = press.key == .illuminationUp
                let atBound = (up && keyboardLight.level >= 0.995) || (!up && keyboardLight.level <= 0.005)
                keyboardLight.step(up: up, fine: fine)
                showLevel(.keyboard)
                if atBound { pulseEdge(direction: up ? 1 : -1) }
            }
        }
        return true
    }

    private func playVolumeFeedback(inverted: Bool) {
        let enabled = UserDefaults.standard.integer(forKey: "com.apple.sound.beep.feedback") == 1
        guard enabled != inverted, !volume.isSilent else { return }
        feedbackSound?.stop()
        feedbackSound = NSSound(contentsOfFile: "/System/Library/LoginPlugins/BezelServices.loginPlugin/Contents/Resources/volume.aiff", byReference: true)
        feedbackSound?.play()
    }

    private func installKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .systemDefined) { [weak self] event in
            guard let press = MediaKeyPress(event), press.isDown else { return }
            MainActor.assumeIsolated { self?.observedKey(press) }
        }
    }

    private func removeKeyMonitor() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
    }

    private func observedKey(_ press: MediaKeyPress) {
        let kind: LevelKind
        switch press.key {
        case .brightnessUp, .brightnessDown: kind = .brightness
        case .illuminationUp, .illuminationDown: kind = .keyboard
        case .volumeUp, .volumeDown, .mute: return
        }
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(120))
            guard let self else { return }
            if kind == .brightness { self.brightness.refresh() } else { self.keyboardLight.refresh() }
            self.showLevel(kind)
        }
    }

    // MARK: - Pointer & Velocity-Gated Hover

    private func startPointerTracking() {
        let globalMove = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshPointer(byMoving: true) }
        }
        let localMove = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] event in
            MainActor.assumeIsolated { self?.refreshPointer(byMoving: true) }
            return event
        }
        // Clicking outside an expanded island (e.g. opened via ⌥C) dismisses it naturally.
        let globalClick = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.handleOutsideClick() }
        }
        mouseMonitors = [globalMove, localMove, globalClick].compactMap { $0 }
    }

    private func handleOutsideClick() {
        guard model.isExpanded, !ownMenuOpen, !hitRect.contains(NSEvent.mouseLocation) else { return }
        collapse()
    }

    private func refreshPointer(byMoving: Bool = false) {
        let mouse = NSEvent.mouseLocation
        let speed = byMoving ? pointerVelocity.sample(point: mouse, at: ProcessInfo.processInfo.systemUptime) : 0
        // While full-screen suppressed (and not showing a banner or expanded), let all clicks pass straight through.
        let suppressedIdle = model.isFullScreenSuppressed && !model.isExpanded && model.banner == nil && model.drop == nil
        let overIsland = !suppressedIdle && hitRect.contains(mouse)
        if panel.ignoresMouseEvents == overIsland { panel.ignoresMouseEvents = !overIsland }

        if overIsland != model.isHovering {
            withAnimation(Self.hover) { model.isHovering = overIsland }
            if overIsland {
                pointerEntered(byMoving: byMoving, speed: speed)
            } else {
                pointerExited()
            }
        } else if overIsland, awaitingHoverSlowdown, speed <= PointerVelocity.slowThreshold {
            awaitingHoverSlowdown = false
            armHoverExpand(delayMs: 85)
        }
    }

    private var hitRect: NSRect {
        let layout = model.layout
        let screen = model.geometry.screenFrame
        let rect = NSRect(x: screen.midX - layout.width / 2, y: screen.maxY - layout.height, width: layout.width, height: layout.height + 2)
        guard model.isExpanded || model.drop != nil else { return rect }
        return rect.insetBy(dx: -10, dy: -8)
    }

    private func pointerEntered(byMoving: Bool, speed: CGFloat) {
        collapseTask?.cancel()
        startWatching()
        guard byMoving, preferences.hoverToExpand, !model.isExpanded,
              !model.isFullScreenSuppressed, model.banner?.kind != .level else { return }
        if speed > PointerVelocity.fastThreshold {
            awaitingHoverSlowdown = true
            dwellTask?.cancel()
        } else {
            awaitingHoverSlowdown = false
            armHoverExpand(delayMs: speed <= PointerVelocity.slowThreshold ? 85 : 130)
        }
    }

    private func armHoverExpand(delayMs: Int) {
        dwellTask?.cancel()
        dwellTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(delayMs))
            guard let self, !Task.isCancelled, self.model.isHovering, NSEvent.pressedMouseButtons == 0 else { return }
            self.expand()
        }
    }

    private func pointerExited() {
        dwellTask?.cancel()
        awaitingHoverSlowdown = false
        guard model.isExpanded else { return }
        collapseTask?.cancel()
        collapseTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(160))
            while let self, !Task.isCancelled, self.ownMenuOpen || self.isSwipingIsland {
                try? await Task.sleep(for: .milliseconds(120))
            }
            guard let self, !Task.isCancelled, !self.model.isHovering else { return }
            self.collapse()
        }
    }

    private func startWatching() {
        guard watchTask == nil else { return }
        watchTask = Task { [weak self] in
            while let self, !Task.isCancelled, self.model.isHovering || self.model.isExpanded {
                try? await Task.sleep(for: .milliseconds(120))
                self.refreshPointer()
            }
            self?.watchTask = nil
        }
    }

    // MARK: - Continuous Interactive Trackpad Gestures

    private func startSwipeTracking() {
        swipeMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            guard let self else { return event }
            return self.handleSwipe(event)
        }
    }

    private func handleSwipe(_ event: NSEvent) -> NSEvent? {
        guard event.window === panel else { return event }
        guard event.hasPreciseScrollingDeltas else { return handleWheel(event) }

        if event.phase.contains(.began) {
            swipeTravel = .zero
            lastVerticalDelta = 0
            gestureAxis = .undecided
            gestureDetentFired = false
            gestureStartExpanded = model.isExpanded
            isSwipingIsland = model.isHovering
        }
        guard isSwipingIsland else { return event }

        let inverted = event.isDirectionInvertedFromDevice
        let dx = inverted ? event.scrollingDeltaX : -event.scrollingDeltaX
        let dy = inverted ? event.scrollingDeltaY : -event.scrollingDeltaY
        swipeTravel.width += dx
        swipeTravel.height += dy
        lastVerticalDelta = dy

        if gestureAxis == .undecided, hypot(swipeTravel.width, swipeTravel.height) >= 6 {
            gestureAxis = abs(swipeTravel.height) >= abs(swipeTravel.width) * 0.9 ? .vertical : .horizontal
            dwellTask?.cancel()
            collapseTask?.cancel()
        }

        if event.phase.contains(.ended) || event.phase.contains(.cancelled) {
            isSwipingIsland = false
            let cancelled = event.phase.contains(.cancelled)
            finishInteractiveGesture(cancelled: cancelled)
            return nil
        }

        switch gestureAxis {
        case .vertical:
            updateVerticalGesture()
        case .horizontal:
            updateHorizontalGesture()
        case .undecided:
            break
        }
        return nil
    }

    private func updateVerticalGesture() {
        let base: CGFloat = gestureStartExpanded ? 1 : 0
        let raw = base + swipeTravel.height / 68.0
        let progress: CGFloat
        if raw > 1 {
            progress = 1 + 0.12 * (1 - exp(-(raw - 1) * 2.5))
        } else if raw < 0 {
            progress = -0.06 * (1 - exp(raw * 2.5))
        } else {
            progress = raw
        }
        let threshold: CGFloat = gestureStartExpanded ? 0.58 : 0.42
        let crossed = gestureStartExpanded ? (progress <= threshold) : (progress >= threshold)
        if crossed != gestureDetentFired {
            gestureDetentFired = crossed
            if crossed { Haptics.tick() }
        }
        withoutAnimation {
            model.gestureExpand = progress
            if progress > 0.08, model.banner != nil { model.banner = nil }
        }
    }

    private func updateHorizontalGesture() {
        guard media.track != nil else { return }
        let normalized = swipeTravel.width / 56.0
        let damped: CGFloat
        if abs(normalized) <= 1 {
            damped = normalized
        } else {
            let excess = abs(normalized) - 1
            damped = (1 + 0.18 * (1 - exp(-excess * 2.5))) * (normalized < 0 ? -1 : 1)
        }
        let armed = abs(damped) >= 0.65
        if armed != gestureDetentFired {
            gestureDetentFired = armed
            if armed { Haptics.tick() }
        }
        withoutAnimation { model.mediaNudge = damped }
    }

    private func finishInteractiveGesture(cancelled: Bool) {
        switch gestureAxis {
        case .vertical:
            let progress = model.gestureExpand ?? (gestureStartExpanded ? 1 : 0)
            let velocity = lastVerticalDelta / 12.0
            let shouldOpen: Bool
            if cancelled {
                shouldOpen = gestureStartExpanded
            } else if gestureStartExpanded {
                shouldOpen = !(progress <= 0.58 || velocity < -1.8)
            } else {
                shouldOpen = progress >= 0.42 || velocity > 1.8
            }
            if shouldOpen {
                expand(velocity: max(velocity, 0))
            } else {
                collapse(velocity: max(-velocity, 0))
            }

        case .horizontal:
            let nudge = model.mediaNudge
            if !cancelled, abs(nudge) >= 0.65, media.track != nil {
                media.send(nudge < 0 ? .next : .previous)
                Haptics.confirm()
            }
            withAnimation(Self.stretch) { model.mediaNudge = 0 }

        case .undecided:
            if model.gestureExpand != nil {
                withAnimation(Self.close) { model.gestureExpand = nil }
            }
        }
        gestureAxis = .undecided
    }

    private func handleWheel(_ event: NSEvent) -> NSEvent? {
        guard model.isHovering else { return event }
        let inverted = event.isDirectionInvertedFromDevice
        let dx = inverted ? event.scrollingDeltaX : -event.scrollingDeltaX
        let dy = inverted ? event.scrollingDeltaY : -event.scrollingDeltaY
        guard max(abs(dx), abs(dy)) >= 0.5, Date.now >= wheelQuietUntil else { return nil }
        wheelQuietUntil = Date.now.addingTimeInterval(0.42)
        if abs(dx) > abs(dy) * 1.4, media.track != nil {
            media.send(dx < 0 ? .next : .previous)
            Haptics.confirm()
            let direction: CGFloat = dx < 0 ? -1 : 1
            withAnimation(.interpolatingSpring(mass: 0.6, stiffness: 460, damping: 24)) { model.mediaNudge = direction * 0.85 }
            Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(110))
                withAnimation(Self.stretch) { self?.model.mediaNudge = 0 }
            }
        } else if abs(dy) > abs(dx) {
            if model.isExpanded {
                if dy < 0 { collapse() }
            } else if dy > 0 {
                expand()
            }
        }
        return nil
    }

    // MARK: - Dual Drop-Zone (Left: Micro-Tray | Right: AirDrop)

    private var notchFrame: NSRect {
        let screen = model.geometry.screenFrame
        let notch = model.geometry.notchSize
        return NSRect(x: screen.midX - notch.width / 2, y: screen.maxY - notch.height, width: notch.width, height: notch.height)
    }

    private var dropReach: NSRect {
        let screen = model.geometry.screenFrame
        let zone = model.layout(for: .drop, hovering: false)
        let size = CGSize(width: zone.width + 150, height: zone.height + 64)
        return NSRect(x: screen.midX - size.width / 2, y: screen.maxY - size.height, width: size.width, height: size.height + 4)
    }

    private func dragMoved(to point: NSPoint) {
        guard preferences.airDrop, !model.isLocked, model.drop?.isLaunching != true else { return }
        let near = dropReach.contains(point)
        if near, model.drop == nil {
            guard let parcel = dragWatcher.currentParcel() else { return }
            dwellTask?.cancel()
            collapseTask?.cancel()
            bannerTask?.cancel()
            withAnimation(Self.open) {
                model.drop = DropSession(icons: parcel.icons, label: parcel.label, count: parcel.count)
                model.banner = nil
            }
            if parcel.kind == .files {
                let urls = parcel.fileURLs
                Task { [weak self] in
                    let thumbnails = await ParcelThumbnails.load(urls, size: 64)
                    guard let self, self.model.drop?.label == parcel.label, !thumbnails.isEmpty else { return }
                    self.model.drop?.icons = thumbnails
                }
            }
            startWatching()
        } else if !near, model.drop != nil {
            endDrop()
            return
        }
        guard model.drop != nil else { return }
        let nextTarget: DropTarget
        if hitRect.contains(point) {
            nextTarget = point.x < model.geometry.screenFrame.midX ? .tray : .airDrop
        } else {
            nextTarget = .none
        }
        if nextTarget != model.drop?.target {
            if nextTarget != .none { Haptics.tick() }
            withAnimation(Self.hover) { model.drop?.target = nextTarget }
        }
        refreshPointer()
    }

    private func dragEnded() {
        dropTask?.cancel()
        dropTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(260))
            guard let self, !Task.isCancelled, self.model.drop?.isLaunching == false else { return }
            self.endDrop()
        }
    }

    private func endDrop() {
        guard model.drop != nil else { return }
        withAnimation(Self.close) { model.drop = nil }
        refreshPointer()
    }

    private func dropped() -> Bool {
        guard let session = model.drop, let parcel = dragWatcher.currentParcel() else {
            endDrop()
            return false
        }
        dropTask?.cancel()
        Haptics.confirm()

        if session.target == .tray {
            let count = tray.stash(parcel)
            withAnimation(Self.close) {
                model.drop = nil
                model.isExpanded = false
                model.inlineLevel = nil
            }
            refreshPointer()
            present(.tray(count: count), for: .seconds(2.0))
            return true
        }

        // Right half (or default): launch parcel into AirDrop.
        withAnimation(.interpolatingSpring(mass: 0.8, stiffness: 360, damping: 28)) { model.drop?.isLaunching = true }
        dropTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(320))
            guard let self, !Task.isCancelled else { return }
            withAnimation(Self.close) {
                self.model.drop = nil
                self.model.isExpanded = false
                self.model.inlineLevel = nil
            }
            self.refreshPointer()
            self.send(parcel)
        }
        return true
    }

    private func share(from source: ShareSource) {
        collapse()
        switch source {
        case .clipboard:
            guard let parcel = ShareParcel.read(.general, readingAddresses: true) else {
                present(.airDrop(.failed), for: .seconds(2.4))
                return
            }
            send(parcel)
        case .chooseFiles:
            let panel = NSOpenPanel()
            panel.allowsMultipleSelection = true
            panel.canChooseDirectories = true
            panel.prompt = tr("隔空投送", "AirDrop")
            panel.message = tr("选择要隔空投送的文件。也可以直接把文件拖到刘海。", "Choose what to AirDrop. You can also drag files straight onto the notch.")
            NSApp.activate()
            panel.begin { [weak self] response in
                guard response == .OK else { return }
                let urls = panel.urls
                MainActor.assumeIsolated { self?.send(ShareParcel(kind: .files, items: urls, fileURLs: urls)) }
            }
        }
    }

    private func shareDirect(_ parcel: ShareParcel) {
        collapse()
        send(parcel)
    }

    private func send(_ parcel: ShareParcel) {
        guard airDrop.send(parcel) else {
            present(.airDrop(.failed), for: .seconds(2.4))
            return
        }
        present(.airDrop(.sending(label: parcel.label)), for: .seconds(4))
    }

    private func airDropFinished(_ outcome: AirDropSender.Outcome) {
        switch outcome {
        case .sent(let count):
            present(.airDrop(.sent(count: count)), for: .seconds(2.8))
        case .failed:
            present(.airDrop(.failed), for: .seconds(2.4))
        case .cancelled:
            guard model.banner?.kind == .airDrop else { return }
            bannerTask?.cancel()
            withAnimation(Self.close) { model.banner = nil }
            refreshPointer()
        }
    }

    #if DEBUG
    func debugDrop(target: DropTarget, launching: Bool = false) {
        let urls = ["/System/Applications/Notes.app", "/System/Library/CoreServices/Finder.app", "/System/Applications/Preview.app"].map(URL.init(fileURLWithPath:))
        let parcel = ShareParcel(kind: .files, items: urls, fileURLs: urls)
        withAnimation(Self.open) {
            model.drop = DropSession(icons: parcel.icons, label: parcel.label, count: parcel.count, target: target, isLaunching: launching)
            model.banner = nil
        }
    }

    func debugEndDrop() { endDrop() }

    func debugAirDrop(_ status: AirDropStatus) {
        present(.airDrop(status), for: .seconds(8))
    }
    #endif

    // MARK: - Window & preferences

    private func lockChanged(_ locked: Bool) {
        guard locked != model.isLocked else { return }
        if locked {
            collapse()
            withAnimation(Self.close) {
                model.isHovering = false
                model.drop = nil
            }
        }
        model.isLocked = locked
        unlockTask?.cancel()
        if !locked {
            isUnlocking = true
            unlockTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(1.0))
                guard let self, !Task.isCancelled else { return }
                self.isUnlocking = false
                self.updateLiveActivity()
            }
        }
        fullScreenChanged()
        updateLiveActivity()
        refreshPointer()
    }

    private func placeWindow() {
        let size = model.windowSize
        let screen = model.geometry.screenFrame
        panel.setFrame(
            NSRect(x: screen.midX - size.width / 2, y: screen.maxY - size.height, width: size.width, height: size.height),
            display: true
        )
    }

    private func screensChanged() {
        brightness.updateDisplay()
        let geometry = NotchGeometry(screen: NotchGeometry.preferredScreen())
        guard geometry != model.geometry else { return }
        withoutAnimation { model.geometry = geometry }
        placeWindow()
        fullScreen.refresh()
    }

    private func applyPreferences(force: Bool = false) {
        let new = IslandPreferences.current
        let old = preferences
        guard force || new != old else { return }
        preferences = new
        Haptics.enabled = new.haptics

        if force || new.nowPlaying != old.nowPlaying {
            new.nowPlaying ? media.start() : media.stop()
        }
        if force || new.devices != old.devices {
            new.devices ? bluetooth.start() : bluetooth.stop()
        }
        if force || new.levels != old.levels {
            new.levels ? takeOverKeys() : releaseKeys()
        }
        if force || new.airDrop != old.airDrop {
            new.airDrop ? dragWatcher.start() : dragWatcher.stop()
            if !new.airDrop { endDrop() }
        }
        if force || new.micMonitor != old.micMonitor {
            new.micMonitor ? microphone.start() : microphone.stop()
        }
        if force || new.avoidFullScreen != old.avoidFullScreen {
            fullScreenChanged()
        }
        if force || new.realTimeSpectrum != old.realTimeSpectrum {
            syncSpectrumTap()
        }
        if force || new.lyrics != old.lyrics || new.nowPlaying != old.nowPlaying {
            lyrics.update(for: media.track, enabled: new.lyrics && new.nowPlaying)
        }
        updateLiveActivity()
    }
}

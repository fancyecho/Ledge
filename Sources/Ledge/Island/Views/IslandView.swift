import SwiftUI

/// Everything that hangs from the notch: one pure-black organic hardware extension that morphs
/// cleanly between idle, live activity, system banners, Dual Drop-Zone, and expanded player.
struct IslandView: View {
    @Environment(IslandModel.self) private var model

    var body: some View {
        ZStack(alignment: .top) {
            IslandShape()
                .environment(\.colorScheme, .dark)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

/// The pure-black island hanging from the top of the screen, with a whisper-thin precision rim
/// when expanded so it stays crisply defined even over dark wallpapers and windows.
private struct IslandShape: View {
    @Environment(IslandModel.self) private var model

    var body: some View {
        let layout = model.layout
        let shape = NotchShape(shoulder: layout.shoulder, cornerRadius: layout.cornerRadius)
        IslandContent(layout: layout)
            .frame(width: layout.width, height: layout.height, alignment: .top)
            .clipShape(shape)
            .background {
                shape
                    .fill(Color.black)
                    .shadow(color: .black.opacity(layout.shadowOpacity), radius: 20, y: 8)
            }
            .overlay {
                shape
                    .strokeBorder(
                        LinearGradient(
                            stops: [
                                .init(color: .white.opacity(0.0), location: 0.0),
                                .init(color: .white.opacity(0.08), location: 0.45),
                                .init(color: .white.opacity(0.11), location: 1.0),
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 0.5
                    )
                    .opacity(layout.rimOpacity)
                    .allowsHitTesting(false)
            }
            .offset(x: model.edgeStretch * 0.35)
            .opacity(layout.isHidden ? 0 : 1)
            .contentShape(shape)
            .onDrop(of: [.fileURL, .url, .image], isTargeted: nil) { _ in model.dropHandler?() ?? false }
            .onTapGesture { model.expand() }
            .contextMenu { IslandMenu() }
    }
}

/// Zero-destruction persistent host with ONE single pixel-locked Hero Artwork layer.
/// Because only a single `ArtworkView` ever exists across compact wings, track banner, and
/// expanded player (with exact interpolated geometry), there is zero ghosting and zero misalignment.
private struct IslandContent: View {
    let layout: IslandLayout
    @Environment(IslandModel.self) private var model
    @Environment(NowPlayingService.self) private var media

    var body: some View {
        let expandT = model.effectiveExpandProgress
        let hasOverlay = model.drop != nil || model.banner != nil
        let expandedVisible = (model.isExpanded || (model.gestureExpand ?? 0) > 0.03) && model.drop == nil
        // Non-overlapping phased opacities prevent compact & expanded text/controls from ghosting.
        let liveAlpha: CGFloat = (model.live != nil && !hasOverlay) ? max(0, 1 - expandT * 3.2) : 0
        let expandAlpha: CGFloat = expandedVisible ? min(max((expandT - 0.24) / 0.56, 0), 1) : 0

        let hero = heroArtworkMetrics(expandT: expandT, expandedVisible: expandedVisible)

        ZStack(alignment: .top) {
            // Layer 1: Persistent Live Activity Wings (+ optional restrained single-line Live Lyrics)
            if let live = model.live {
                let liveSize = bodySize(of: .live(live))
                LiveActivityView(live: live, reservesHeroArtwork: hero != nil && live.leading == .artwork)
                    .frame(width: liveSize.width, height: liveSize.height)
                    .opacity(liveAlpha)
                    .blur(radius: (1 - liveAlpha) * 2.5)
                    .allowsHitTesting(liveAlpha > 0.5)
            }

            // Layer 2: Persistent Expanded Player / Tray / Utility Shelf
            if expandedVisible {
                let expandedSize = bodySize(of: .expanded)
                ExpandedIslandView(reservesHeroArtwork: hero != nil)
                    .frame(width: expandedSize.width, height: expandedSize.height)
                    .opacity(expandAlpha)
                    .blur(radius: (1 - expandAlpha) * 3.0)
                    .scaleEffect(0.96 + 0.04 * expandAlpha, anchor: .top)
                    .allowsHitTesting(expandAlpha > 0.5)
            }

            // Layer 3: Transient Banners & Dual Drop-Zone
            if let session = model.drop {
                let dropSize = bodySize(of: .drop)
                DropZoneView(session: session)
                    .frame(width: dropSize.width, height: dropSize.height)
                    .transition(.islandReveal)
            } else if let banner = model.banner, !expandedVisible {
                let bannerSize = bodySize(of: .banner(banner))
                BannerView(banner: banner, reservesHeroArtwork: hero != nil && banner.kind == .track)
                    .frame(width: bannerSize.width, height: bannerSize.height)
                    .id(banner.subject)
                    .transition(.islandReveal)
            }

            // Layer 4: Single Persistent Hero Artwork — smoothly glides & scales with 0 ghosting!
            if let hero {
                HeroArtworkLayer(metrics: hero)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func bodySize(of state: IslandState) -> CGSize {
        let stateLayout = model.layout(for: state, hovering: false)
        return CGSize(width: stateLayout.width - stateLayout.shoulder * 2, height: stateLayout.height)
    }

    private func heroArtworkMetrics(expandT: CGFloat, expandedVisible: Bool) -> HeroArtworkMetrics? {
        guard media.track != nil, model.drop == nil else { return nil }
        let notchH = model.geometry.notchSize.height
        let showInLive = model.live?.leading == .artwork && model.banner == nil
        let showInTrack = model.banner?.kind == .track && !expandedVisible
        let showInPlayer = expandedVisible && model.expandedPage == .main

        // Compact wing slot (22×22, r=6)
        let compactSize: CGFloat = 22
        let compactRadius: CGFloat = 6
        let compactInset: CGFloat = 10
        let compactY = (notchH - compactSize) / 2

        // Expanded WidePlayer slot (56×56, r=12) — mathematically locked to WidePlayer's top-leading!
        let playerSize: CGFloat = 56
        let playerRadius: CGFloat = 12
        let playerInset: CGFloat = 18
        let playerY = notchH + 10

        if showInTrack {
            return HeroArtworkMetrics(
                x: layout.shoulder + 16,
                y: notchH + (IslandModel.bannerDrop - 4 - 32) / 2,
                size: 32,
                cornerRadius: 8,
                opacity: 1,
                glowOpacity: 0.08,
                interactive: false
            )
        }

        if showInLive && showInPlayer {
            // Pure continuous hero glide between compact wing and expanded player!
            let t = expandT
            return HeroArtworkMetrics(
                x: layout.shoulder + compactInset + (playerInset - compactInset) * t,
                y: compactY + (playerY - compactY) * t,
                size: compactSize + (playerSize - compactSize) * t,
                cornerRadius: compactRadius + (playerRadius - compactRadius) * t,
                opacity: 1,
                glowOpacity: 0.24 * Double(t),
                interactive: t > 0.72
            )
        }

        if showInPlayer {
            // E.g. expanding from lock screen padlock or from tray tab back to player.
            let alpha = min(max((expandT - 0.15) / 0.65, 0), 1)
            return HeroArtworkMetrics(
                x: layout.shoulder + playerInset,
                y: playerY,
                size: playerSize,
                cornerRadius: playerRadius,
                opacity: alpha,
                glowOpacity: 0.24 * Double(alpha),
                interactive: alpha > 0.72
            )
        }

        if showInLive {
            // Staying in compact live wings (or fading out if switching expanded page to tray).
            let alpha: CGFloat = expandedVisible ? max(0, 1 - expandT * 3.2) : 1
            guard alpha > 0.01 else { return nil }
            return HeroArtworkMetrics(
                x: layout.shoulder + compactInset,
                y: compactY,
                size: compactSize,
                cornerRadius: compactRadius,
                opacity: alpha,
                glowOpacity: 0,
                interactive: false
            )
        }

        return nil
    }
}

private struct HeroArtworkMetrics {
    var x: CGFloat
    var y: CGFloat
    var size: CGFloat
    var cornerRadius: CGFloat
    var opacity: CGFloat
    var glowOpacity: Double
    var interactive: Bool
}

private struct HeroArtworkLayer: View {
    let metrics: HeroArtworkMetrics
    @Environment(NowPlayingService.self) private var media

    var body: some View {
        Button {
            Haptics.soft()
            media.openSourceApp()
        } label: {
            ArtworkView(size: metrics.size, cornerRadius: metrics.cornerRadius)
                .background {
                    RoundedRectangle(cornerRadius: metrics.cornerRadius, style: .continuous)
                        .fill(media.accent ?? .clear)
                        .blur(radius: 14)
                        .opacity(metrics.glowOpacity)
                }
        }
        .buttonStyle(PressScaleStyle())
        .allowsHitTesting(metrics.interactive)
        .help(metrics.interactive ? tr("打开正在播放的 App", "Open the playing app") : "")
        .opacity(metrics.opacity)
        .offset(x: metrics.x, y: metrics.y)
    }
}

/// Locked: a closed padlock; on unlocking it springs open, as on iPhone.
private struct LockGlyph: View {
    let isOpen: Bool

    var body: some View {
        Image(systemName: isOpen ? "lock.open.fill" : "lock.fill")
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(isOpen ? Color.green : .white)
            .contentTransition(.symbolEffect(.replace))
            .symbolEffect(.bounce, value: isOpen)
            .frame(width: 20)
    }
}

/// Right-click on the island: playback controls, mic mute, settings, and quit.
private struct IslandMenu: View {
    @Environment(IslandModel.self) private var model
    @Environment(NowPlayingService.self) private var media
    @Environment(MicrophoneMonitor.self) private var microphone

    var body: some View {
        if media.track != nil {
            Button(media.isPlaying ? tr("暂停", "Pause") : tr("播放", "Play")) { media.send(.toggle) }
            Button(tr("下一首", "Next Track")) { media.send(.next) }
            Button(tr("上一首", "Previous Track")) { media.send(.previous) }
            if !model.isLocked { Divider() }
        }
        if !model.isLocked {
            if microphone.isActive {
                Button(microphone.isMuted ? tr("取消静音麦克风", "Unmute Microphone") : tr("静音麦克风", "Mute Microphone")) {
                    model.micToggleHandler?()
                }
                Divider()
            }
            Button(tr("灵动岛设置…", "Island Settings…")) { model.settingsHandler?(.island) }
            Button(tr("退出 Ledge", "Quit Ledge")) { NSApp.terminate(nil) }
        }
    }
}

/// The island's outline: concave continuous shoulders pouring smoothly out of the menu bar and
/// continuous squircle-like bottom corners. Conforms to `InsettableShape` for crisp hairline rims.
nonisolated struct NotchShape: InsettableShape {
    var shoulder: CGFloat
    var cornerRadius: CGFloat
    var insetAmount: CGFloat = 0

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(shoulder, cornerRadius) }
        set {
            shoulder = newValue.first
            cornerRadius = newValue.second
        }
    }

    func inset(by amount: CGFloat) -> NotchShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }

    func path(in rect: CGRect) -> Path {
        let rRect = CGRect(
            x: rect.minX + insetAmount,
            y: rect.minY,
            width: max(rect.width - insetAmount * 2, 0),
            height: max(rect.height - insetAmount, 0)
        )
        let s = max(min(shoulder, rRect.width / 4, rRect.height / 2), 0)
        let r = max(min(cornerRadius - insetAmount * 0.5, (rRect.width - s * 2) / 2, rRect.height - s), 0)
        let ks: CGFloat = 0.58
        let kc: CGFloat = 0.62
        var path = Path()
        path.move(to: CGPoint(x: rRect.minX, y: rRect.minY))
        path.addCurve(
            to: CGPoint(x: rRect.minX + s, y: rRect.minY + s),
            control1: CGPoint(x: rRect.minX + s * ks, y: rRect.minY),
            control2: CGPoint(x: rRect.minX + s, y: rRect.minY + s * (1 - ks))
        )
        path.addLine(to: CGPoint(x: rRect.minX + s, y: rRect.maxY - r))
        path.addCurve(
            to: CGPoint(x: rRect.minX + s + r, y: rRect.maxY),
            control1: CGPoint(x: rRect.minX + s, y: rRect.maxY - r * (1 - kc)),
            control2: CGPoint(x: rRect.minX + s + r * (1 - kc), y: rRect.maxY)
        )
        path.addLine(to: CGPoint(x: rRect.maxX - s - r, y: rRect.maxY))
        path.addCurve(
            to: CGPoint(x: rRect.maxX - s, y: rRect.maxY - r),
            control1: CGPoint(x: rRect.maxX - s - r * (1 - kc), y: rRect.maxY),
            control2: CGPoint(x: rRect.maxX - s, y: rRect.maxY - r * (1 - kc))
        )
        path.addLine(to: CGPoint(x: rRect.maxX - s, y: rRect.minY + s))
        path.addCurve(
            to: CGPoint(x: rRect.maxX, y: rRect.minY),
            control1: CGPoint(x: rRect.maxX - s, y: rRect.minY + s * (1 - ks)),
            control2: CGPoint(x: rRect.maxX - s * ks, y: rRect.minY)
        )
        path.closeSubpath()
        return path
    }
}

/// Alcove-style liquid-ink reveal: zero delay, tight 3.2pt optical micro-blur + subtle scale
/// synced to high-stiffness spring physics so content coalesces organically out of black glass.
private struct IslandReveal: ViewModifier {
    let isActive: Bool

    func body(content: Content) -> some View {
        content
            .opacity(isActive ? 0 : 1)
            .blur(radius: isActive ? 3.2 : 0)
            .scaleEffect(isActive ? 0.95 : 1, anchor: .top)
    }
}

extension AnyTransition {
    static var islandReveal: AnyTransition {
        .asymmetric(
            insertion: .modifier(active: IslandReveal(isActive: true), identity: IslandReveal(isActive: false))
                .animation(.interpolatingSpring(mass: 0.8, stiffness: 380, damping: 30)),
            removal: .modifier(active: IslandReveal(isActive: true), identity: IslandReveal(isActive: false))
                .animation(.easeOut(duration: 0.12))
        )
    }
}

/// Content for the two wings beside the notch, kept clear of the camera housing between them.
struct WingsLayout<Leading: View, Trailing: View>: View {
    var inset: CGFloat = 14
    let leading: Leading
    let trailing: Trailing
    @Environment(IslandModel.self) private var model

    init(inset: CGFloat = 14, @ViewBuilder leading: () -> Leading, @ViewBuilder trailing: () -> Trailing) {
        self.inset = inset
        self.leading = leading()
        self.trailing = trailing()
    }

    var body: some View {
        HStack(spacing: 0) {
            leading.frame(maxWidth: .infinity, alignment: .leading)
            Color.clear.frame(width: model.geometry.notchSize.width + 8)
            trailing.frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, inset)
        .frame(height: model.geometry.notchSize.height)
    }
}

// MARK: - Live activity

/// The island at rest: artwork + equalizer (or mic mute pill / padlock), plus an optional serene
/// single-line Live Lyric strip gently tucked below the notch when enabled.
private struct LiveActivityView: View {
    let live: LiveActivity
    let reservesHeroArtwork: Bool
    @Environment(IslandModel.self) private var model
    @Environment(NowPlayingService.self) private var media

    var body: some View {
        VStack(spacing: 0) {
            WingsLayout(inset: 10) {
                leading
            } trailing: {
                trailing
            }
            if model.showsLiveLyrics && !model.isLocked {
                CompactLyricLine()
                    .frame(height: IslandModel.lyricDrop)
                    .padding(.horizontal, 14)
                    .transition(.opacity)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var leading: some View {
        switch live.leading {
        case .artwork:
            HStack(spacing: 5) {
                if reservesHeroArtwork {
                    Color.clear.frame(width: 22, height: 22)
                } else {
                    ArtworkView(size: 22, cornerRadius: 6)
                }
                if live.micActive {
                    MicStatusButton(isMuted: live.micMuted, compact: true) {
                        model.micToggleHandler?()
                    }
                }
            }
        case .mic(let muted):
            MicStatusButton(isMuted: muted, compact: false) {
                model.micToggleHandler?()
            }
        case .locked, .unlocked:
            LockGlyph(isOpen: live.leading == .unlocked)
        case nil:
            EmptyView()
        }
    }

    @ViewBuilder
    private var trailing: some View {
        switch live.trailing {
        case .equalizer:
            EqualizerBars(isPlaying: media.isPlaying, tint: media.accent ?? .white, maxHeight: 17)
        case .mic(let muted):
            Text(muted ? tr("静音", "Muted") : tr("麦开", "Live"))
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(muted ? Color.red.opacity(0.88) : Color.orange.opacity(0.92))
                .fixedSize()
        case nil:
            EmptyView()
        }
    }
}

/// Restrained single-line synced lyric tucked below the notch while music plays.
struct CompactLyricLine: View {
    @Environment(NowPlayingService.self) private var media
    @Environment(LyricsService.self) private var lyrics

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.2)) { context in
            let current = lyrics.line(at: media.position(at: context.date))
            ZStack {
                if let current {
                    Text(current.text)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.82))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .id(current.time)
                        .transition(.asymmetric(
                            insertion: .opacity.combined(with: .offset(y: 4)),
                            removal: .opacity.combined(with: .offset(y: -4))
                        ))
                }
            }
            .frame(maxWidth: .infinity)
            .animation(.interpolatingSpring(mass: 0.7, stiffness: 320, damping: 28), value: current?.time)
        }
        .allowsHitTesting(false)
    }
}

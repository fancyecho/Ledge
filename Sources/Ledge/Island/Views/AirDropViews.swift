import SwiftUI

/// AirDrop's blue, for its slot and for confirming a delivery.
enum AirDropColor {
    static let deep = Color(red: 0.22, green: 0.56, blue: 1)
    static let light = Color(red: 0.48, green: 0.80, blue: 1)
}

// MARK: - Dual Drop-Zone (Left: Tray | Right: AirDrop)

/// Dragging files, images, or links toward the notch opens two calm drop zones:
/// Left keeps it in the Tray; Right sends immediately via AirDrop.
struct DropZoneView: View {
    let session: DropSession

    var body: some View {
        let airDropHot = session.target == .airDrop
        let trayHot = session.target == .tray

        VStack(spacing: 0) {
            // What's being carried. What letting go does is said on the slot under the pointer.
            WingsLayout(inset: IslandMetrics.expandedInset) {
                HStack(spacing: 6) {
                    if let icon = session.icons.first {
                        Image(nsImage: icon)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: 16, height: 16)
                            .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                    }
                    Text(session.label)
                        .font(.island(.small, weight: .medium))
                        .foregroundStyle(.ink(.secondary))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            } trailing: {
                EmptyView()
            }

            HStack(spacing: 10) {
                DropSlot(
                    title: trayHot ? tr("松手暂存", "Drop to Stash") : tr("暂存区", "Tray"),
                    subtitle: tr("随用随拖出", "Hold for later"),
                    tint: .white,
                    isTargeted: trayHot,
                    isDimmed: airDropHot || session.isLaunching
                ) {
                    Image(systemName: "tray.and.arrow.down.fill")
                        .font(.system(size: 17, weight: .semibold))
                }

                DropSlot(
                    title: airDropHot ? tr("松手投送", "Drop to Send") : tr("隔空投送", "AirDrop"),
                    subtitle: tr("发给附近设备", "Send nearby"),
                    tint: AirDropColor.light,
                    waves: session.isLaunching ? .launching : airDropHot ? .calling : nil,
                    isTargeted: airDropHot,
                    isDimmed: trayHot
                ) {
                    AirDropGlyph(size: 19)
                }
                .overlay {
                    if session.isLaunching {
                        ParcelStack(icons: session.icons, count: session.count, isLifted: true, isLaunching: true)
                            .frame(width: 44, height: 40)
                    }
                }
            }
            .padding(.horizontal, IslandMetrics.expandedInset)
            .padding(.top, 6)
            .padding(.bottom, 14)
            .frame(maxHeight: .infinity)
        }
        .foregroundStyle(.white)
        .animation(IslandMotion.hover, value: session.target)
    }
}

private struct DropSlot<Glyph: View>: View {
    let title: String
    let subtitle: String
    let tint: Color
    var waves: RadarWaves.Mood?
    let isTargeted: Bool
    let isDimmed: Bool
    @ViewBuilder let glyph: Glyph

    private static var glyphInset: CGFloat { 14 }
    private static var glyphWidth: CGFloat { 24 }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        HStack(spacing: 10) {
            glyph
                .foregroundStyle(isTargeted ? tint : tint.opacity(0.68))
                .scaleEffect(isTargeted ? 1.10 : 1)
                .frame(width: Self.glyphWidth)

            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.island(.body, weight: .semibold))
                    .foregroundStyle(.ink(isTargeted ? .primary : .secondary))
                    .contentTransition(.interpolate)
                Text(subtitle)
                    .font(.island(.small))
                    .foregroundStyle(.ink(.quaternary))
            }
            .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Self.glyphInset)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            ZStack {
                shape.fill(tint.opacity(isTargeted ? 0.16 : 0.06))
                if let waves {
                    // The rings leave from the glyph itself and stay inside the slot they belong to.
                    RadarWaves(sourceX: Self.glyphInset + Self.glyphWidth / 2, mood: waves)
                        .clipShape(shape)
                        .transition(.opacity)
                }
            }
        }
        .overlay {
            shape.strokeBorder(
                tint.opacity(isTargeted ? 0.42 : 0.12),
                style: StrokeStyle(lineWidth: isTargeted ? 1 : 0.6, dash: isTargeted ? [] : [4, 3])
            )
        }
        .scaleEffect(isTargeted ? 1.02 : 1)
        .opacity(isDimmed ? 0.45 : 1)
    }
}

/// Rings spreading from the AirDrop glyph. With Reduce Motion on they stand still.
private struct RadarWaves: View {
    enum Mood {
        case calling, launching
    }

    let sourceX: CGFloat
    let mood: Mood
    @State private var start = Date.now
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { context in
            let time = context.date.timeIntervalSince(start)
            Canvas { canvas, size in
                let center = CGPoint(x: sourceX, y: size.height / 2)
                let reach = size.width - sourceX
                let rings = 3
                let speed = mood == .launching ? 1.3 : 0.5
                let strength = mood == .launching ? 0.8 : 0.36
                for ring in 0..<rings {
                    let moved = reduceMotion ? 0.12 : time * speed
                    let phase = (moved + Double(ring) / Double(rings)).truncatingRemainder(dividingBy: 1)
                    let radius = 14 + phase * reach
                    // Faint near the glyph as well, so a ring grows out of it instead of popping up.
                    let fade = min(phase / 0.12, 1) * pow(1 - phase, 1.6) * strength
                    let circle = Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
                    canvas.stroke(circle, with: .color(AirDropColor.light.opacity(fade)), lineWidth: 1.2)
                }
            }
        }
        .allowsHitTesting(false)
    }
}

private struct ParcelStack: View {
    let icons: [NSImage]
    let count: Int
    let isLifted: Bool
    let isLaunching: Bool

    var body: some View {
        ZStack {
            ForEach(Array(icons.prefix(3).enumerated()).reversed(), id: \.offset) { index, icon in
                Image(nsImage: icon)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 36, height: 36)
                    .shadow(color: .black.opacity(0.42), radius: 4, y: 2)
                    .rotationEffect(.degrees(index == 1 ? -10 : index == 2 ? 10 : 0))
                    .offset(x: index == 1 ? -6 : index == 2 ? 6 : 0)
            }
        }
        .scaleEffect(isLaunching ? 0.12 : 1)
        .offset(x: isLaunching ? -26 : 0, y: isLaunching ? -54 : 0)
        .opacity(isLaunching ? 0 : 1)
    }
}

// MARK: - Beside the notch

struct AirDropWings: View {
    let status: AirDropStatus

    var body: some View {
        BannerWings {
            HStack(spacing: 6) {
                AirDropGlyph(size: 16, isSending: isSending)
                    .foregroundStyle(AirDropColor.light)
                    .frame(width: 18)
                Text(tr("隔空投送", "AirDrop"))
                    .font(.island(.body, weight: .semibold))
                    .foregroundStyle(.ink(.primary))
                    .lineLimit(1)
            }
        } trailing: {
            Group {
                switch status {
                case .sending(let label):
                    Text(label)
                        .foregroundStyle(.ink(.tertiary))
                        .lineLimit(1)
                        .truncationMode(.middle)
                case .sent(let count):
                    HStack(spacing: 4) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(AirDropColor.light)
                            .symbolEffect(.bounce, value: count)
                        Text(count > 1 ? tr("已送出 \(count) 个", "\(count) sent") : tr("已送出", "Sent"))
                    }
                case .failed:
                    Text(tr("没有送出", "Not sent"))
                        .foregroundStyle(.ink(.quaternary))
                }
            }
            .font(.island(.body, weight: .semibold))
        }
        .foregroundStyle(.white)
    }

    private var isSending: Bool {
        if case .sending = status { return true }
        return false
    }
}

// MARK: - Tray shelf (inside the expanded island)

/// Shows stashed files/images/links in a clean horizontal strip: drag any card directly out into
/// any app, click to copy, AirDrop one item, or clear the tray.
struct TrayShelfView: View {
    @Environment(IslandModel.self) private var model
    @Environment(TrayStore.self) private var tray
    @State private var overflow = ScrollEdges()

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                HStack(spacing: 5) {
                    Image(systemName: "tray.full.fill")
                        .font(.island(.small, weight: .semibold))
                        .foregroundStyle(.ink(.tertiary))
                    Text(tr("暂存区 · 拖出或点按复制", "Tray · Drag out or click to copy"))
                        .font(.island(.small, weight: .medium))
                        .foregroundStyle(.ink(.quaternary))
                }
                Spacer()
                if !tray.isEmpty {
                    Button {
                        Haptics.soft()
                        withAnimation(IslandMotion.open) { tray.clearWithUndo() }
                    } label: {
                        Text(tr("清空", "Clear"))
                            .font(.island(.small, weight: .semibold))
                            .foregroundStyle(.ink(.tertiary))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2.5)
                            .background(Capsule().fill(Color.white.opacity(0.08)))
                    }
                    .buttonStyle(PressScaleStyle())
                }
            }

            if tray.isEmpty, let cleared = tray.recentlyCleared {
                ClearedTrayNotice(count: cleared.count) {
                    Haptics.soft()
                    withAnimation(IslandMotion.open) { tray.undoClear() }
                }
                .frame(height: 68)
                .transition(.opacity)
            } else {
                cards
            }
        }
        .onAppear { tray.pruneUnavailable() }
    }

    private var cards: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(tray.items) { item in
                    TrayItemCard(item: item)
                        .transition(.asymmetric(
                            insertion: .opacity.combined(with: .scale(scale: 0.88)),
                            removal: .opacity.combined(with: .scale(scale: 0.85))
                        ))
                }
            }
        }
        .onScrollGeometryChange(for: ScrollEdges.self) { geometry in
            ScrollEdges(
                leading: geometry.contentOffset.x > 1,
                trailing: geometry.contentOffset.x + geometry.containerSize.width < geometry.contentSize.width - 1
            )
        } action: { _, edges in
            withAnimation(IslandMotion.highlight) { overflow = edges }
        }
        .mask(EdgeFade(leading: overflow.leading, trailing: overflow.trailing))
        .frame(height: 68)
    }
}

/// Shown for a few seconds after "Clear", so a misclick never costs what was set aside.
private struct ClearedTrayNotice: View {
    let count: Int
    let undo: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "trash")
                .font(.island(.body, weight: .semibold))
                .foregroundStyle(.ink(.tertiary))
            Text(tr("已清空 \(count) 项", count == 1 ? "Cleared 1 item" : "Cleared \(count) items"))
                .font(.island(.body, weight: .medium))
                .foregroundStyle(.ink(.secondary))
            Button(action: undo) {
                Text(tr("撤销", "Undo"))
                    .font(.island(.small, weight: .semibold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Color.white.opacity(0.9)))
                    .contentShape(.capsule)
            }
            .buttonStyle(PressScaleStyle())
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Which ends of a horizontal strip have more content past them.
private struct ScrollEdges: Equatable {
    var leading = false
    var trailing = false
}

/// Fades a strip's edges where more cards wait beyond them, so the overflow is visible.
private struct EdgeFade: View {
    let leading: Bool
    let trailing: Bool

    var body: some View {
        HStack(spacing: 0) {
            LinearGradient(colors: [.black.opacity(leading ? 0 : 1), .black], startPoint: .leading, endPoint: .trailing)
                .frame(width: 18)
            Rectangle()
            LinearGradient(colors: [.black, .black.opacity(trailing ? 0 : 1)], startPoint: .leading, endPoint: .trailing)
                .frame(width: 18)
        }
    }
}

private struct TrayItemCard: View {
    let item: TrayItem
    @Environment(IslandModel.self) private var model
    @Environment(TrayStore.self) private var tray
    @State private var hovering = false
    @State private var copied = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        VStack(spacing: 4) {
            ZStack {
                TrayThumbnail(item: item)
                    .frame(width: 44, height: 38)
                    .opacity(copied ? 0.35 : (hovering ? 0.55 : 1))
                if copied {
                    Image(systemName: "checkmark")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                } else if hovering {
                    // Clicking copies; say so where the pointer already is.
                    Image(systemName: "doc.on.doc.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.ink(.primary))
                        .transition(.opacity)
                }
            }
            Text(copied ? tr("已复制", "Copied") : item.title)
                .font(.island(.small, weight: .medium))
                .foregroundStyle(.ink(copied ? .primary : .secondary))
                .lineLimit(1)
                // A file's ending tells what it is; a site is known by its beginning.
                .truncationMode(item.kind == .link ? .tail : .middle)
                .minimumScaleFactor(0.9)
                .frame(width: 66)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 6)
        .background {
            shape.fill(Color.white.opacity(hovering ? 0.13 : 0.07))
        }
        .overlay {
            shape.strokeBorder(Color.white.opacity(hovering ? 0.16 : 0.07), lineWidth: 0.5)
        }
        .overlay(alignment: .topTrailing) {
            if hovering {
                HStack(spacing: 0) {
                    CardButton(fill: AirDropColor.deep.opacity(0.9), help: tr("隔空投送", "AirDrop")) {
                        model.shareParcelHandler?(item.parcel)
                    } glyph: {
                        AirDropGlyph(size: 12)
                    }
                    CardButton(fill: Color.black.opacity(0.72), help: tr("移出暂存区", "Remove from Tray")) {
                        withAnimation(IslandMotion.close) { tray.remove(item.id) }
                    } glyph: {
                        Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
                    }
                }
                .transition(.opacity)
            }
        }
        .contentShape(shape)
        .onTapGesture {
            Haptics.soft()
            tray.copyToClipboard(item)
            withAnimation(IslandMotion.highlight) { copied = true }
            Task {
                try? await Task.sleep(for: .milliseconds(900))
                withAnimation(IslandMotion.swap) { copied = false }
            }
        }
        .onDrag {
            Haptics.soft()
            model.trayDragHandler?()
            return item.itemProvider()
        }
        .onHover { hovering = $0 }
        .animation(IslandMotion.highlight, value: hovering)
        .help(item.title)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.title)
        .accessibilityHint(tr("点按复制，或拖到其他 App", "Click to copy, or drag into another app"))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(named: tr("隔空投送", "AirDrop")) { model.shareParcelHandler?(item.parcel) }
        .accessibilityAction(named: tr("移出暂存区", "Remove from Tray")) { tray.remove(item.id) }
    }
}

/// A file's picture fills its frame; a link, which has none, is a quiet symbol in one.
private struct TrayThumbnail: View {
    let item: TrayItem

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
        Group {
            if item.kind == .link {
                Image(systemName: "link")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.ink(.secondary))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.white.opacity(0.08))
            } else {
                Color.clear.overlay {
                    Image(nsImage: item.thumbnail)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                }
            }
        }
        .clipShape(shape)
    }
}

/// A small round button on a Tray card: an 18pt circle with a 24pt target around it.
private struct CardButton<Glyph: View>: View {
    let fill: Color
    let help: String
    let action: () -> Void
    @ViewBuilder let glyph: Glyph

    var body: some View {
        Button {
            Haptics.soft()
            action()
        } label: {
            glyph
                .foregroundStyle(.white)
                .frame(width: 18, height: 18)
                .background(Circle().fill(fill))
                .frame(width: 24, height: 24)
                .contentShape(.circle)
        }
        .buttonStyle(PressScaleStyle())
        .help(help)
    }
}

// MARK: - Quiet

/// The open island with nothing playing and nothing in the Tray: the way back to what played last,
/// and the two things the notch does with files.
struct QuickShelf: View {
    @Environment(IslandModel.self) private var model
    @State private var clipboard: ShareParcel.Kind?

    var body: some View {
        HStack(spacing: 8) {
            QuietCard()
            ParcelTile(
                title: tr("暂存", "Tray"),
                help: tr("把文件、图片或链接放进暂存区，之后拖到别的 App", "Keep files, images or links here, then drag them into another app"),
                clipboard: clipboard,
                action: { model.stashHandler?($0) }
            ) {
                Image(systemName: "tray.and.arrow.down.fill").font(.system(size: 15, weight: .semibold))
            }
            ParcelTile(
                title: tr("投送", "AirDrop"),
                help: tr("隔空投送给附近的设备", "AirDrop to a device nearby"),
                clipboard: clipboard,
                action: { model.shareHandler?($0) }
            ) {
                AirDropGlyph(size: 18)
            }
        }
        .frame(height: 56)
        .task { clipboard = await ShareParcel.peekClipboard() }
    }
}

/// What the player shows while nothing plays: what played last, with a click back to its app. On the
/// lock screen it keeps that to itself.
struct QuietCard: View {
    @Environment(IslandModel.self) private var model
    @Environment(NowPlayingService.self) private var media

    var body: some View {
        if !model.isLocked, let last = media.lastPlayed {
            let app = media.appName(last.bundleID)
            Button {
                Haptics.soft()
                media.openSourceApp()
            } label: {
                row(title: last.track.title, subtitle: app.map { tr("上次在 \($0) 播放", "Last played in \($0)") } ?? last.track.artist) {
                    if let artwork = last.artwork {
                        Image(nsImage: artwork).resizable().aspectRatio(contentMode: .fill)
                    } else if let icon = media.appIcon(last.bundleID) {
                        AppIconArtwork(icon: icon)
                    } else {
                        placeholder
                    }
                }
                .contentShape(.rect)
            }
            .buttonStyle(PressScaleStyle())
            .help(app.map { tr("打开 \($0)", "Open \($0)") } ?? "")
        } else {
            row(title: tr("没有正在播放", "Nothing playing"), subtitle: tr("播放后在这里控制", "Press play in any app")) {
                placeholder
            }
        }
    }

    private var placeholder: some View {
        Image(systemName: "music.note")
            .font(.system(size: 17, weight: .medium))
            .foregroundStyle(.ink(.quaternary))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.white.opacity(0.07))
    }

    private func row<Art: View>(title: String, subtitle: String, @ViewBuilder artwork: () -> Art) -> some View {
        HStack(spacing: 12) {
            artwork()
                .frame(width: 48, height: 48)
                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.island(.body, weight: .semibold))
                    .foregroundStyle(.ink(.secondary))
                Text(subtitle)
                    .font(.island(.small))
                    .foregroundStyle(.ink(.quaternary))
            }
            .lineLimit(1)
            Spacer(minLength: 0)
        }
    }
}

/// One thing to do with files. A click asks which; with something fitting on the clipboard, it
/// offers that too.
private struct ParcelTile<Glyph: View>: View {
    let title: String
    let help: String
    let clipboard: ShareParcel.Kind?
    let action: (ShareSource) -> Void
    @ViewBuilder let glyph: Glyph
    @State private var hovering = false

    var body: some View {
        Group {
            if let clipboard {
                Menu {
                    Button(tr("选择文件…", "Choose Files…")) { choose(.chooseFiles) }
                    Button(Self.name(of: clipboard)) { choose(.clipboard) }
                } label: {
                    face
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
            } else {
                Button { choose(.chooseFiles) } label: { face }
                    .buttonStyle(PressScaleStyle())
            }
        }
        .onHover { hovering = $0 }
        .animation(IslandMotion.highlight, value: hovering)
        .help(help)
    }

    private func choose(_ source: ShareSource) {
        Haptics.soft()
        action(source)
    }

    private var face: some View {
        let shape = RoundedRectangle(cornerRadius: 13, style: .continuous)
        return VStack(spacing: 4) {
            glyph
                .frame(height: 20)
            Text(title)
                .font(.island(.small, weight: .medium))
                .lineLimit(1)
        }
        .foregroundStyle(.ink(hovering ? .primary : .secondary))
        .frame(width: 64, height: 56)
        .background(shape.fill(Color.white.opacity(hovering ? 0.14 : 0.07)))
        .overlay { shape.strokeBorder(Color.white.opacity(hovering ? 0.14 : 0.07), lineWidth: 0.5) }
        .contentShape(shape)
    }

    private static func name(of kind: ShareParcel.Kind) -> String {
        switch kind {
        case .link: tr("剪贴板里的链接", "Link on the Clipboard")
        case .image: tr("剪贴板里的图片", "Image on the Clipboard")
        case .files: tr("剪贴板里的文件", "Files on the Clipboard")
        }
    }
}

import SwiftUI

/// Restrained AirDrop blue for radar waves and drop confirmation.
enum AirDropColor {
    static let deep = Color(red: 0.22, green: 0.56, blue: 1)
    static let light = Color(red: 0.48, green: 0.80, blue: 1)
}

// MARK: - Dual Drop-Zone (Left: Tray | Right: AirDrop)

/// Dragging files, images, or links toward the notch opens two calm drop zones:
/// Left keeps it in the Tray; Right sends immediately via AirDrop.
struct DropZoneView: View {
    let session: DropSession
    @Environment(IslandModel.self) private var model

    var body: some View {
        let notch = model.geometry.notchSize
        let airDropHot = session.target == .airDrop
        let trayHot = session.target == .tray

        ZStack(alignment: .top) {
            // Subtle AirDrop radar waves radiate from the right zone when hovered.
            if airDropHot || session.isLaunching {
                RadarWaves(source: CGPoint(x: 0.72, y: notch.height * 0.7), isTargeted: airDropHot, isLaunching: session.isLaunching)
                    .transition(.opacity)
            }

            VStack(spacing: 0) {
                // Header beside the camera showing the dragged parcel's name & count.
                WingsLayout(inset: 16) {
                    HStack(spacing: 6) {
                        if let icon = session.icons.first {
                            Image(nsImage: icon)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .frame(width: 15, height: 15)
                                .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                        }
                        Text(session.label)
                            .font(.island(.footnote, weight: .medium))
                            .foregroundStyle(.ink(.secondary))
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                } trailing: {
                    Text(session.count > 1 ? tr("\(session.count) 项", "\(session.count) items") : tr("松手放入", "Drop"))
                        .font(.island(.footnote, weight: .medium))
                        .foregroundStyle(.ink(.quaternary))
                }

                // Dual drop targets
                HStack(spacing: 10) {
                    DropSlot(
                        symbol: "tray.and.arrow.down.fill",
                        title: trayHot ? tr("松手暂存", "Drop to Stash") : tr("暂存区", "Tray"),
                        subtitle: tr("随用随拖出", "Hold for later"),
                        tint: .white,
                        isTargeted: trayHot,
                        isDimmed: airDropHot || session.isLaunching
                    )

                    DropSlot(
                        symbol: "dot.radiowaves.up.forward",
                        title: airDropHot ? tr("松手投送", "Drop to Send") : tr("隔空投送", "AirDrop"),
                        subtitle: tr("发给附近设备", "Send nearby"),
                        tint: AirDropColor.light,
                        isTargeted: airDropHot,
                        isDimmed: trayHot
                    )
                    .overlay {
                        if session.isLaunching {
                            ParcelStack(icons: session.icons, count: session.count, isLifted: true, isLaunching: true)
                                .frame(width: 44, height: 40)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 6)
                .padding(.bottom, 13)
                .frame(maxHeight: .infinity)
            }
        }
        .foregroundStyle(.white)
        .animation(IslandMotion.hover, value: session.target)
    }
}

private struct DropSlot: View {
    let symbol: String
    let title: String
    let subtitle: String
    let tint: Color
    let isTargeted: Bool
    let isDimmed: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 15, style: .continuous)
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(isTargeted ? tint : tint.opacity(0.68))
                .scaleEffect(isTargeted ? 1.10 : 1)
                .frame(width: 24)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.island(.body, weight: .semibold))
                    .foregroundStyle(.white.opacity(isTargeted ? 0.98 : 0.85))
                    .contentTransition(.interpolate)
                Text(subtitle)
                    .font(.island(.footnote))
                    .foregroundStyle(.ink(.quaternary))
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 13)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            shape.fill(tint.opacity(isTargeted ? 0.16 : 0.06))
        }
        .overlay {
            shape.strokeBorder(
                tint.opacity(isTargeted ? 0.42 : 0.10),
                style: StrokeStyle(lineWidth: isTargeted ? 1 : 0.6, dash: isTargeted ? [] : [4, 3])
            )
        }
        .scaleEffect(isTargeted ? 1.02 : 1)
        .opacity(isDimmed ? 0.45 : 1)
    }
}

/// Concentric rings radiating subtly from the AirDrop half of the drop zone.
private struct RadarWaves: View {
    let source: CGPoint
    let isTargeted: Bool
    let isLaunching: Bool
    @State private var start = Date.now

    var body: some View {
        TimelineView(.animation) { context in
            let time = context.date.timeIntervalSince(start)
            Canvas { canvas, size in
                let center = CGPoint(x: size.width * source.x, y: source.y)
                let reach = hypot(size.width / 2, size.height - source.y) + 8
                let rings = 3
                let speed = isLaunching ? 1.3 : 0.56
                let strength = isLaunching ? 0.72 : 0.55
                for ring in 0..<rings {
                    let phase = (time * speed + Double(ring) / Double(rings)).truncatingRemainder(dividingBy: 1)
                    let radius = 16 + phase * reach
                    let fade = pow(1 - phase, 1.8) * strength
                    let circle = Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
                    canvas.stroke(circle, with: .color(AirDropColor.light.opacity(fade * 0.20)), lineWidth: 5)
                    canvas.stroke(circle, with: .color(AirDropColor.deep.opacity(fade * 0.80)), lineWidth: 1.3)
                }
            }
        }
        .background {
            RadialGradient(
                colors: [AirDropColor.deep.opacity(isTargeted ? 0.22 : 0.08), .clear],
                center: UnitPoint(x: source.x, y: 0.2),
                startRadius: 0,
                endRadius: 155
            )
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
        WingsLayout(inset: 14) {
            HStack(spacing: 6) {
                Image(systemName: "dot.radiowaves.up.forward")
                    .font(.island(.headline, weight: .semibold))
                    .foregroundStyle(AirDropColor.light)
                    .symbolEffect(.variableColor.iterative.dimInactiveLayers, isActive: isSending)
                    .symbolEffectsRemoved(!isSending)
                    .frame(minWidth: 18)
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
                        .font(.island(.footnote, weight: .semibold))
                        .foregroundStyle(.ink(.tertiary))
                    Text(tr("暂存区 · 拖出或点按复制", "Tray · Drag out or click to copy"))
                        .font(.island(.footnote, weight: .medium))
                        .foregroundStyle(.ink(.quaternary))
                }
                Spacer()
                if !tray.isEmpty {
                    Button {
                        Haptics.soft()
                        withAnimation(IslandMotion.open) { tray.clearWithUndo() }
                    } label: {
                        Text(tr("清空", "Clear"))
                            .font(.island(.footnote, weight: .semibold))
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
                    .font(.island(.footnote, weight: .semibold))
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
                Image(nsImage: item.thumbnail)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 44, height: 38)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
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
                .font(.island(.caption, weight: .medium))
                .foregroundStyle(.ink(copied ? .primary : .secondary))
                .lineLimit(1)
                .truncationMode(.middle)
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
                    CardButton(symbol: "dot.radiowaves.up.forward", fill: AirDropColor.deep.opacity(0.9),
                               help: tr("隔空投送", "AirDrop")) {
                        model.shareParcelHandler?(item.parcel)
                    }
                    CardButton(symbol: "xmark", fill: Color.black.opacity(0.72),
                               help: tr("移出暂存区", "Remove from Tray")) {
                        withAnimation(IslandMotion.close) { tray.remove(item.id) }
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

/// A small round button on a Tray card: an 18pt circle with a 24pt target around it.
private struct CardButton: View {
    let symbol: String
    let fill: Color
    let help: String
    let action: () -> Void

    var body: some View {
        Button {
            Haptics.soft()
            action()
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 9, weight: .bold))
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

// MARK: - Idle expanded utility shelf

/// Calm, monochrome dark-glass utility tiles shown when the island is opened with nothing playing
/// and nothing stashed in the Tray: AirDrop files, AirDrop clipboard, and quick Audio Output switching.
struct QuickShelf: View {
    @Environment(IslandModel.self) private var model
    @State private var clipboard: ShareParcel.Kind?

    var body: some View {
        HStack(spacing: 8) {
            ShelfTile(
                symbol: "dot.radiowaves.up.forward",
                title: tr("隔空投送", "AirDrop"),
                subtitle: tr("选择文件", "Pick files"),
                help: tr("选择文件隔空投送，或直接将文件拖到刘海", "Choose files to AirDrop, or drag them onto the notch")
            ) {
                Haptics.soft()
                model.shareHandler?(.chooseFiles)
            }

            ShelfTile(
                symbol: clipboardSymbol,
                title: clipboardTitle,
                subtitle: clipboard == nil ? tr("暂无内容", "Empty") : tr("隔空投送", "AirDrop"),
                help: clipboard == nil
                    ? tr("复制文件、图片或链接后，可在此隔空投送", "Copy a file, image or link to AirDrop it here")
                    : tr("把刚复制的内容隔空投送到附近设备", "AirDrop what you just copied"),
                isEnabled: clipboard != nil
            ) {
                Haptics.soft()
                model.shareHandler?(.clipboard)
            }

            OutputShelfTile()
        }
        .task { clipboard = await ShareParcel.peekClipboard() }
    }

    private var clipboardSymbol: String {
        switch clipboard {
        case .link: "link"
        case .image: "photo"
        case .files: "doc.on.doc"
        case nil: "doc.on.clipboard"
        }
    }

    private var clipboardTitle: String {
        switch clipboard {
        case .link: tr("链接", "Link")
        case .image: tr("图片", "Image")
        case .files: tr("文件", "Files")
        case nil: tr("剪贴板", "Clipboard")
        }
    }
}

private struct ShelfTile: View {
    let symbol: String
    let title: String
    let subtitle: String
    let help: String
    var isEnabled = true
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 13, style: .continuous)
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white.opacity(isEnabled ? (hovering ? 1 : 0.85) : 0.28))
                    .contentTransition(.symbolEffect(.replace))
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.island(.footnote, weight: .semibold))
                        .foregroundStyle(.white.opacity(isEnabled ? 0.92 : 0.34))
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.island(.caption))
                        .foregroundStyle(.white.opacity(isEnabled ? 0.48 : 0.22))
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .padding(.horizontal, 11)
            .padding(.vertical, 9)
            .background {
                shape.fill(Color.white.opacity(isEnabled ? (hovering ? 0.13 : 0.07) : 0.04))
            }
            .overlay {
                shape.strokeBorder(Color.white.opacity(isEnabled ? (hovering ? 0.14 : 0.07) : 0.04), lineWidth: 0.5)
            }
            .contentShape(shape)
        }
        .buttonStyle(PressScaleStyle())
        .disabled(!isEnabled)
        .onHover { hovering = $0 }
        .animation(IslandMotion.highlight, value: hovering)
        .help(help)
    }
}

private struct OutputShelfTile: View {
    @Environment(SystemVolume.self) private var volume
    @Environment(BluetoothMonitor.self) private var bluetooth
    @State private var hovering = false

    var body: some View {
        let route = bluetooth.refine(volume.route)
        let shape = RoundedRectangle(cornerRadius: 13, style: .continuous)
        Menu {
            Section(tr("输出到", "Play On")) {
                ForEach(volume.outputs) { output in
                    Toggle(isOn: Binding(get: { output.id == volume.outputID }, set: { _ in
                        Haptics.soft()
                        volume.selectOutput(output.id)
                    })) {
                        Label(output.route.name, systemImage: bluetooth.refine(output.route).symbol)
                    }
                }
            }
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: route.symbol)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white.opacity(hovering ? 1 : 0.85))
                    .contentTransition(.symbolEffect(.replace))
                VStack(alignment: .leading, spacing: 1) {
                    Text(tr("声音输出", "Output"))
                        .font(.island(.footnote, weight: .semibold))
                        .foregroundStyle(.ink(.primary))
                        .lineLimit(1)
                    Text(route.name.isEmpty ? tr("默认", "Default") : DeviceSymbol.shortName(route.name))
                        .font(.island(.caption))
                        .foregroundStyle(.ink(.quaternary))
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .padding(.horizontal, 11)
            .padding(.vertical, 9)
            .background {
                shape.fill(Color.white.opacity(hovering ? 0.13 : 0.07))
            }
            .overlay {
                shape.strokeBorder(Color.white.opacity(hovering ? 0.14 : 0.07), lineWidth: 0.5)
            }
            .contentShape(shape)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .onHover { hovering = $0 }
        .animation(IslandMotion.highlight, value: hovering)
        .help(tr("切换音频输出设备", "Switch audio output device"))
    }
}

import AppKit
import SwiftUI

/// The current track's artwork; the playing app's icon when there is none.
struct ArtworkView: View {
    let size: CGFloat
    let cornerRadius: CGFloat
    @Environment(NowPlayingService.self) private var media
    @Environment(IslandModel.self) private var model

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        ZStack {
            if let artwork = media.artwork {
                Image(nsImage: artwork)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fill)
                    .transition(.opacity)
            } else if let icon = media.sourceIcon {
                AppIconArtwork(icon: icon)
            } else {
                shape.fill(Color.white.opacity(0.09))
                Image(systemName: "music.note")
                    .font(.system(size: size * 0.40, weight: .semibold))
                    .foregroundStyle(.ink(.quaternary))
            }
        }
        .frame(width: size, height: size)
        .clipShape(shape)
        .overlay { shape.strokeBorder(Color.white.opacity(0.14), lineWidth: 0.5) }
        .scaleEffect(media.isPlaying || media.track == nil ? 1 : 0.93)
        .brightness(media.isPlaying || media.track == nil ? 0 : -0.10)
        .animation(IslandMotion.open, value: media.isPlaying)
        .animation(IslandMotion.swap, value: media.artwork)
        .offset(x: model.mediaNudge * size * 0.24)
        .rotation3DEffect(.degrees(model.mediaNudge * -10), axis: (x: 0, y: 1, z: 0))
    }
}

/// An app's icon standing in for artwork. Icons come with a clear margin around their rounded square;
/// enlarging past it lets the square itself fill the artwork's shape instead of sitting in a frame.
struct AppIconArtwork: View {
    let icon: NSImage

    var body: some View {
        Image(nsImage: icon)
            .resizable()
            .interpolation(.high)
            .aspectRatio(contentMode: .fit)
            // macOS icons draw an 824-point body on a 1024-point canvas; a hair more hides its edge.
            .scaleEffect(1024 / 824 * 1.02)
    }
}

/// Six-bar audio waveform:
/// - Exact Retina pixel alignment (`barWidth: 2.0pt` = 4px, `spacing: 1.5pt` = 3px) so every bar
///   renders with razor-sharp uniform thickness (zero subpixel "粗粗细细" aliasing).
/// - A soft tint taken from the artwork, light enough to read on black.
/// - Driven by 1024-pt AGC FFT when real-time mode is enabled & authorized, settling cleanly to
///   dots on silence or mute; falls back to 0%-CPU CoreAnimation keyframes when off.
/// - With Reduce Motion on, a still waveform while playing and dots while paused.
struct EqualizerBars: View {
    let isPlaying: Bool
    var tint: Color = .white
    var barCount = AudioSpectrumTap.barCount
    var barWidth: CGFloat = 2.0
    var spacing: CGFloat = 1.5
    var maxHeight: CGFloat = 17
    @Environment(AudioSpectrumTap.self) private var spectrum
    @Environment(SystemVolume.self) private var volume
    @AppStorage(Pref.islandRealTimeSpectrum) private var realTimeEnabled = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Center-weighted brightness so the shape reads as a waveform, not a bar chart.
    private static let opacities: [Double] = [0.74, 0.90, 1.0, 1.0, 0.90, 0.74]

    var body: some View {
        let totalWidth = CGFloat(barCount) * barWidth + CGFloat(max(barCount - 1, 0)) * spacing
        let useLiveFFT = realTimeEnabled && spectrum.isReceivingRealAudio && !reduceMotion
        let barColor = Self.appleTint(from: tint)

        Group {
            if useLiveFFT {
                let silent = !isPlaying || volume.isSilent
                HStack(alignment: .center, spacing: spacing) {
                    ForEach(0..<barCount, id: \.self) { index in
                        let level: CGFloat = silent ? 0 : (index < spectrum.bands.count ? spectrum.bands[index] : 0)
                        let rawHeight = barWidth + (maxHeight - barWidth) * level
                        // Snap to 0.5pt (integer Retina pixels) for crisp vertical caps.
                        let barHeight = (rawHeight * 2).rounded() / 2
                        Capsule()
                            .fill(barColor)
                            .frame(width: barWidth, height: max(barWidth, barHeight))
                            .opacity(Self.opacities[index % Self.opacities.count])
                    }
                }
                .animation(IslandMotion.meter, value: spectrum.bands)
                .animation(IslandMotion.swap, value: silent)
            } else {
                EqualizerLayers(
                    isPlaying: isPlaying && !volume.isSilent,
                    isStill: reduceMotion,
                    color: NSColor(barColor),
                    barCount: barCount,
                    barWidth: barWidth,
                    spacing: spacing
                )
            }
        }
        .frame(width: totalWidth, height: maxHeight)
        .opacity(isPlaying ? 1 : 0.45)
        .animation(IslandMotion.swap, value: isPlaying)
        .accessibilityHidden(true)
    }

    /// A light pastel version of the artwork's accent: saturated colors look heavy as thin bars on black.
    private static func appleTint(from color: Color) -> Color {
        let ns = NSColor(color)
        guard let rgb = ns.usingColorSpace(.sRGB) else { return .white.opacity(0.92) }
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        rgb.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        guard s > 0.04 else { return .white.opacity(0.92) }
        let softSat = min(max(s * 0.42, 0.20), 0.38)
        let bright = max(b, 0.92)
        return Color(hue: h, saturation: softSat, brightness: min(bright, 0.96))
    }
}

/// Runs as Core Animation keyframes so the window server animates them at full refresh rate with ~0% CPU.
private struct EqualizerLayers: NSViewRepresentable {
    let isPlaying: Bool
    let isStill: Bool
    let color: NSColor
    let barCount: Int
    let barWidth: CGFloat
    let spacing: CGFloat

    func makeNSView(context: Context) -> EqualizerNSView {
        EqualizerNSView(barCount: barCount, barWidth: barWidth, spacing: spacing)
    }

    func updateNSView(_ view: EqualizerNSView, context: Context) {
        view.update(isPlaying: isPlaying, isStill: isStill, color: color)
    }
}

final class EqualizerNSView: NSView {
    private static let barOpacities: [Float] = [0.74, 0.90, 1.0, 1.0, 0.90, 0.74]

    private let bars: [CALayer]
    private let barWidth: CGFloat
    private var isPlaying = false
    private var isStill = false
    private var color: NSColor?

    private var isDancing: Bool { isPlaying && !isStill }

    /// Heights without the dance: dots when paused, a still waveform when playing with Reduce Motion.
    private func restingHeight(_ index: Int) -> CGFloat {
        guard isPlaying, isStill else { return barWidth }
        let profile: [CGFloat] = [0.34, 0.62, 0.94, 0.72, 0.52, 0.28]
        return max(barWidth, (bounds.height * profile[index % profile.count] * 2).rounded() / 2)
    }

    init(barCount: Int, barWidth: CGFloat, spacing: CGFloat) {
        self.barWidth = barWidth
        bars = (0..<barCount).map { _ in CALayer() }
        super.init(frame: .zero)
        wantsLayer = true
        for (index, bar) in bars.enumerated() {
            bar.cornerRadius = barWidth / 2
            bar.cornerCurve = .circular
            bar.opacity = Self.barOpacities[index % Self.barOpacities.count]
            bar.frame = CGRect(x: CGFloat(index) * (barWidth + spacing), y: 0, width: barWidth, height: barWidth)
            layer?.addSublayer(bar)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (index, bar) in bars.enumerated() {
            bar.position.y = bounds.midY
            if !isDancing { bar.bounds.size.height = restingHeight(index) }
        }
        CATransaction.commit()
        if isDancing { startDancing() }
    }

    func update(isPlaying playing: Bool, isStill still: Bool, color newColor: NSColor) {
        if newColor != color {
            color = newColor
            let cg = newColor.cgColor
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            bars.forEach { $0.backgroundColor = cg }
            CATransaction.commit()
        }
        guard playing != isPlaying || still != isStill else { return }
        isPlaying = playing
        isStill = still
        if isDancing {
            startDancing()
        } else {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for bar in bars {
                if let current = bar.presentation()?.bounds { bar.bounds = current }
                bar.removeAnimation(forKey: "dance")
            }
            CATransaction.commit()
            CATransaction.begin()
            CATransaction.setAnimationDuration(0.28)
            CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeOut))
            for (index, bar) in bars.enumerated() { bar.bounds.size.height = restingHeight(index) }
            CATransaction.commit()
        }
    }

    private func startDancing() {
        guard bounds.height > 0 else { return }
        for (index, bar) in bars.enumerated() {
            bar.add(Self.dance(for: index, of: bars.count, height: bounds.height, floor: barWidth), forKey: "dance")
        }
    }

    private static func dance(for index: Int, of count: Int, height: CGFloat, floor: CGFloat) -> CAKeyframeAnimation {
        let patterns: [[Double]] = [
            [0.20, 0.66, 0.30, 0.82, 0.24, 0.58, 0.36, 0.74, 0.20],
            [0.48, 0.24, 0.88, 0.40, 0.74, 0.28, 0.84, 0.46, 0.48],
            [0.38, 0.98, 0.34, 0.74, 0.94, 0.38, 0.68, 0.26, 0.38],
            [0.70, 0.34, 0.92, 0.28, 0.86, 0.48, 0.32, 0.82, 0.70],
            [0.32, 0.72, 0.26, 0.84, 0.42, 0.76, 0.28, 0.60, 0.32],
            [0.24, 0.56, 0.32, 0.70, 0.22, 0.62, 0.30, 0.52, 0.24],
        ]
        let middle = Double(count - 1) / 2
        let reach = 1 - 0.34 * abs(Double(index) - middle) / max(middle, 1)
        let animation = CAKeyframeAnimation(keyPath: "bounds.size.height")
        animation.values = patterns[index % patterns.count].map { max(floor, height * $0 * reach) }
        animation.duration = 1.40 + Double((index * 7) % 6) * 0.17
        animation.timeOffset = Double(index) * 0.29
        animation.calculationMode = .cubic
        animation.repeatCount = .infinity
        animation.isRemovedOnCompletion = false
        return animation
    }
}

/// Clickable live microphone privacy indicator: orange when active, red slashed when hardware-muted.
struct MicStatusButton: View {
    let isMuted: Bool
    var compact = false
    let action: () -> Void
    @Environment(MicrophoneMonitor.self) private var microphone
    @State private var hovering = false

    var body: some View {
        let devices = microphone.deviceNames.joined(separator: "、")
        let diameter: CGFloat = compact ? 18 : 22
        Button(action: action) {
            Image(systemName: isMuted ? "mic.slash.fill" : "mic.fill")
                .font(.system(size: compact ? 10 : 12, weight: .semibold))
                .foregroundStyle(isMuted ? Color.red.opacity(0.92) : Color.orange)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: diameter, height: diameter)
                .background(
                    Circle().fill((isMuted ? Color.red : Color.orange).opacity(hovering ? 0.28 : 0.16))
                )
                // Hovering opens the island under the pointer and shifts this button a few points;
                // the target reaches past the circle so a click already on its way still lands.
                .contentShape(Circle().inset(by: -5))
        }
        .buttonStyle(PressScaleStyle())
        .onHover { hovering = $0 }
        .animation(IslandMotion.highlight, value: hovering)
        .help(devices.isEmpty
            ? (isMuted ? tr("点击取消静音麦克风", "Click to unmute microphone") : tr("点击静音麦克风", "Click to mute microphone"))
            : (isMuted ? tr("已静音：\(devices)。点击取消静音", "Muted: \(devices). Click to unmute")
                       : tr("正在使用：\(devices)。点击全部静音", "In use: \(devices). Click to mute all")))
        .accessibilityLabel(isMuted ? tr("麦克风已静音", "Microphone muted") : tr("麦克风开启中", "Microphone active"))
    }
}

/// One line of text that glides at native display refresh rate (120Hz on ProMotion) only when it overflows.
struct MarqueeText: View {
    let text: String
    let font: Font

    @State private var textWidth: CGFloat = 0
    @State private var startedAt = Date.now
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let gap: CGFloat = 34
    private static let speed: Double = 26
    private static let pause: Double = 2.6

    var body: some View {
        Text(text)
            .font(font)
            .lineLimit(1)
            .hidden()
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .leading) {
                GeometryReader { proxy in
                    let overflows = textWidth > proxy.size.width + 1
                    if overflows, reduceMotion {
                        Text(text).font(font).lineLimit(1).frame(width: proxy.size.width, alignment: .leading)
                    } else {
                        TimelineView(.animation(paused: !overflows)) { context in
                            let shift = overflows ? offset(at: context.date) : 0
                            HStack(spacing: Self.gap) {
                                label
                                if overflows { label }
                            }
                            .offset(x: -shift)
                            .frame(width: proxy.size.width, alignment: .leading)
                            .mask(fade(leading: min(shift, textWidth + Self.gap - shift, 6), trailing: overflows ? 14 : 0))
                        }
                    }
                }
            }
            .background(label.hidden().onGeometryChange(for: CGFloat.self) { $0.size.width } action: { textWidth = $0 })
            .clipped()
            .onChange(of: text) { startedAt = .now }
    }

    private var label: some View {
        Text(text).font(font).lineLimit(1).fixedSize()
    }

    private func offset(at date: Date) -> CGFloat {
        let distance = Double(textWidth + Self.gap)
        let cycle = Self.pause + distance / Self.speed
        let t = date.timeIntervalSince(startedAt).truncatingRemainder(dividingBy: cycle)
        return t < Self.pause ? 0 : CGFloat((t - Self.pause) * Self.speed)
    }

    /// The leading edge fades only once text has scrolled past it, so the first letter starts whole.
    private func fade(leading: CGFloat, trailing: CGFloat) -> some View {
        HStack(spacing: 0) {
            LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing)
                .frame(width: leading)
            Rectangle()
            LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                .frame(width: trailing)
        }
    }
}

// MARK: - Levels

struct LevelIcon: View {
    let hud: LevelHUD

    var body: some View {
        icon
            .font(.islandGlyph())
            .foregroundStyle(.ink(hud.isSilent ? .quaternary : .primary))
            .contentTransition(.symbolEffect(.replace))
            .frame(width: 20)
    }

    private var icon: Image {
        switch hud.kind {
        case .volume:
            if hud.isSilent { return Image(systemName: "speaker.slash.fill") }
            if let route = hud.route, route.isPersonal { return Image(systemName: route.symbol) }
            return Image(systemName: "speaker.wave.3.fill", variableValue: hud.value)
        case .brightness:
            return Image(systemName: hud.value < 0.5 ? "sun.min.fill" : "sun.max.fill")
        case .keyboard:
            return Image(systemName: hud.value < 0.5 ? "light.min" : "light.max")
        }
    }
}

/// Level bar that thickens on hover and stretches elastically when dragged past 0% or 100%.
/// Plain white by default; semantic colors are opt-in.
struct LevelBar: View {
    let hud: LevelHUD
    /// Thickness at rest; hovering or dragging adds 2pt.
    var restingThickness: CGFloat = 5
    var onChange: ((Double) -> Void)?
    var onOverdrag: ((CGFloat) -> Void)?
    /// True when a drag starts, false when it ends.
    var onEditingChanged: ((Bool) -> Void)?

    @AppStorage(Pref.hudColorful) private var colorful = false
    /// Not there for the preview in Settings.
    @Environment(IslandModel.self) private var model: IslandModel?
    @State private var hovering = false
    @State private var dragging = false
    @State private var overdrag: CGFloat = 0

    private var stops: [(at: Double, color: RGB)] {
        guard colorful else { return [(0, RGB(red: 1, green: 1, blue: 1))] }
        switch hud.kind {
        case .volume:
            let green = RGB(red: 0.32, green: 0.84, blue: 0.52)
            let amber = RGB(red: 0.98, green: 0.76, blue: 0.30)
            let red = RGB(red: 0.98, green: 0.38, blue: 0.34)
            return [(0.63, green), (0.68, amber), (0.82, amber), (0.87, red)]
        case .brightness:
            return [(0, RGB(red: 0.52, green: 0.52, blue: 0.56)), (1, RGB(red: 1, green: 1, blue: 1))]
        case .keyboard:
            return [(0, RGB(red: 0.54, green: 0.58, blue: 0.68)), (1, RGB(red: 0.90, green: 0.93, blue: 1))]
        }
    }

    var body: some View {
        let value = hud.isSilent ? 0 : hud.value
        let thickness: CGFloat = hovering || dragging ? restingThickness + 2 : restingThickness
        let color = Self.color(at: value, in: stops)
        let stretch = abs(overdrag)
        GeometryReader { proxy in
            let width = proxy.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.16))
                let filled = value > 0 ? max(width * value, thickness) : 0
                Capsule()
                    .fill(color.opacity(colorful ? 0.95 : 0.92))
                    .frame(width: filled)
            }
            .frame(height: max(thickness - stretch * 0.14, 4))
            .scaleEffect(x: 1 + stretch / max(width, 1), y: 1, anchor: overdrag < 0 ? .trailing : .leading)
            .frame(maxHeight: .infinity)
            .contentShape(.rect)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        if !dragging { onEditingChanged?(true) }
                        dragging = true
                        model?.isAdjusting = true
                        let raw = drag.location.x / max(width, 1)
                        let clamped = min(max(raw, 0), 1)
                        onChange?(clamped)
                        let excess: CGFloat
                        if raw < 0 {
                            excess = -rubberBand(-raw * width)
                        } else if raw > 1 {
                            excess = rubberBand((raw - 1) * width)
                        } else {
                            excess = 0
                        }
                        if excess != overdrag {
                            overdrag = excess
                            onOverdrag?(excess)
                        }
                    }
                    .onEnded { _ in
                        dragging = false
                        model?.isAdjusting = false
                        onEditingChanged?(false)
                        if overdrag != 0 {
                            withAnimation(IslandMotion.stretch) { overdrag = 0 }
                            onOverdrag?(0)
                        }
                    }
            )
        }
        .frame(height: 22)
        .onHover { hovering = $0 }
        .animation(dragging ? IslandMotion.tracking : IslandMotion.hover, value: value)
        .animation(IslandMotion.hover, value: thickness)
        .accessibilityElement()
        .accessibilityValue("\(Int((value * 100).rounded()))%")
        .accessibilityAdjustableAction { direction in
            let step = direction == .increment ? 1.0 / 16 : -1.0 / 16
            onChange?(min(max(value + step, 0), 1))
        }
    }

    private func rubberBand(_ delta: CGFloat) -> CGFloat {
        let limit: CGFloat = 6
        return limit * (1 - exp(-delta / 26))
    }

    static func color(at fraction: Double, in stops: [(at: Double, color: RGB)]) -> Color {
        guard let first = stops.first, let last = stops.last else { return .white }
        let x = min(max(fraction, 0), 1)
        if x <= first.at { return first.color.color }
        if x >= last.at { return last.color.color }
        let upper = stops.firstIndex { $0.at >= x } ?? stops.count - 1
        let a = stops[upper - 1], b = stops[upper]
        let t = (x - a.at) / max(b.at - a.at, 0.0001)
        let from = a.color.hsb, to = b.color.hsb
        var hueStep = to.hue - from.hue
        if abs(hueStep) > 0.5 { hueStep -= hueStep.sign == .minus ? -1 : 1 }
        let hue = (from.hue + hueStep * t).truncatingRemainder(dividingBy: 1)
        return Color(hue: hue < 0 ? hue + 1 : hue, saturation: from.saturation + (to.saturation - from.saturation) * t,
                     brightness: from.brightness + (to.brightness - from.brightness) * t)
    }
}

extension RGB {
    var color: Color { Color(.sRGB, red: red, green: green, blue: blue) }
}

// MARK: - Batteries

struct BatteryGlyph: View {
    let level: Int
    var isCharging = false
    var tint: Color = .white

    @State private var shown = false

    var body: some View {
        GeometryReader { proxy in
            let height = proxy.size.height
            let nub = max(height * 0.13, 1.5)
            let bodyWidth = proxy.size.width - nub - 1
            HStack(spacing: 1) {
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: height * 0.3, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.38), lineWidth: 1)
                    RoundedRectangle(cornerRadius: height * 0.18, style: .continuous)
                        .fill(tint)
                        .frame(width: max((bodyWidth - 4) * CGFloat(shown ? level : 0) / 100, 1.5))
                        .padding(2)
                    if isCharging {
                        Image(systemName: "bolt.fill")
                            .font(.system(size: height * 0.62, weight: .heavy))
                            .foregroundStyle(.white)
                            .shadow(color: .black.opacity(0.55), radius: 1)
                            .frame(maxWidth: .infinity)
                    }
                }
                .frame(width: bodyWidth)
                RoundedRectangle(cornerRadius: 1)
                    .fill(Color.white.opacity(0.38))
                    .frame(width: nub, height: height * 0.36)
            }
        }
        .onAppear {
            withAnimation(IslandMotion.settle) { shown = true }
        }
        .accessibilityElement()
        .accessibilityLabel(tr("电量 \(level)%", "Battery \(level)%"))
    }
}

struct BatteryRing: View {
    let level: Int
    var size: CGFloat = 15
    var lineWidth: CGFloat = 2.4

    @State private var shown = false

    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.16), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: shown ? CGFloat(level) / 100 : 0)
                .stroke(level <= 20 ? Color.red : Color.green, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: size, height: size)
        .onAppear {
            withAnimation(IslandMotion.settle.delay(0.05)) { shown = true }
        }
    }
}

extension BatteryState {
    var tint: Color {
        if isPluggedIn { return .green }
        if level <= 20 { return .red }
        return ProcessInfo.processInfo.isLowPowerModeEnabled ? .yellow : .white
    }
}

/// A crisp circular transport button with subtle hover lift and whisper-light haptic tap.
struct IslandButton: View {
    let symbol: String
    var size: CGFloat = 15
    let label: String
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button {
            Haptics.soft()
            action()
        } label: {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: size * 2.05, height: size * 2.05)
                .background(Circle().fill(Color.white.opacity(hovering ? 0.13 : 0)))
                .contentShape(.circle)
        }
        .buttonStyle(PressScaleStyle())
        .foregroundStyle(.white.opacity(hovering ? 1 : 0.90))
        .onHover { hovering = $0 }
        .animation(IslandMotion.highlight, value: hovering)
        .accessibilityLabel(label)
    }
}

struct PressScaleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.88 : 1)
            .animation(IslandMotion.press, value: configuration.isPressed)
    }
}

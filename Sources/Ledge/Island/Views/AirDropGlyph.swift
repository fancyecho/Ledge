import SwiftUI

/// AirDrop's mark: two rings open at the bottom around a dot. SF Symbols has no AirDrop symbol for
/// apps to use, and its radio-wave symbols read as RSS or Wi-Fi.
struct AirDropGlyph: View {
    var size: CGFloat = 15
    /// Rings light up outward, one after the other, while something is being sent.
    var isSending = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !isSending || reduceMotion)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            ZStack {
                ForEach(AirDropMark.Part.allCases, id: \.self) { part in
                    AirDropMark(part: part)
                        .fill(.foreground)
                        .opacity(isSending && !reduceMotion ? Self.glow(of: part, at: time) : 1)
                }
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private static func glow(of part: AirDropMark.Part, at time: Double) -> Double {
        let delay = switch part {
        case .dot: 0.0
        case .inner: 0.16
        case .outer: 0.32
        }
        let phase = (time / 1.2 - delay).truncatingRemainder(dividingBy: 1)
        return 0.35 + 0.65 * pow(max(cos(phase * 2 * .pi), 0), 1.5)
    }
}

nonisolated struct AirDropMark: Shape {
    enum Part: CaseIterable {
        case dot, inner, outer
    }

    let part: Part

    func path(in rect: CGRect) -> Path {
        let side = min(rect.width, rect.height)
        // The gap at the bottom lifts the weight upward; the center sits lower to balance it.
        let center = CGPoint(x: rect.midX, y: rect.midY + side * 0.05)
        let line = side * 0.115
        switch part {
        case .dot:
            let radius = side * 0.115
            return Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
        case .inner:
            return ring(center: center, radius: side * 0.265, line: line)
        case .outer:
            return ring(center: center, radius: side * 0.485 - line / 2, line: line)
        }
    }

    private func ring(center: CGPoint, radius: CGFloat, line: CGFloat) -> Path {
        var arc = Path()
        // 0° points right and angles run clockwise on screen: from lower left, over the top, to lower right.
        arc.addArc(center: center, radius: radius, startAngle: .degrees(128), endAngle: .degrees(52), clockwise: false)
        return arc.strokedPath(StrokeStyle(lineWidth: line, lineCap: .round))
    }
}

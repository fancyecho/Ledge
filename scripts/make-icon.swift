// Renders Ledge's app icon: a refined dark-titanium macOS tile with a sculpted obsidian notch
// shelf pouring from the top edge, featuring a luminous pastel album square and six-bar waveform.
// Usage: swift scripts/make-icon.swift [iconset-dir] [preview.png]
import AppKit

/// Drawn on a 1024 canvas with y pointing up, following the macOS icon grid (824pt body).
func drawIcon(in ctx: CGContext) {
    let tileRect = CGRect(x: 100, y: 100, width: 824, height: 824)
    let tile = superellipse(in: tileRect, exponent: 5)

    ctx.layer(shadow: black(0.32), blur: 32, offset: CGSize(width: 0, height: -12)) {
        // Deep brushed graphite / dark obsidian display backdrop
        ctx.fillVertical(tile, [
            (0.0, rgb(0.18, 0.19, 0.23)),
            (0.55, rgb(0.10, 0.11, 0.14)),
            (1.0, rgb(0.06, 0.06, 0.08)),
        ])

        ctx.clipped(tile) {
            // Subtle luminous atmospheric glow beneath the notch (ambient artwork bleed)
            ctx.fillRadial(
                tile,
                [(0.0, rgb(0.52, 0.68, 1.0, 0.24)), (0.55, rgb(0.42, 0.50, 0.95, 0.08)), (1.0, rgb(0, 0, 0, 0))],
                center: CGPoint(x: 512, y: 650),
                radius: 420
            )
            ctx.fillRadial(
                tile,
                [(0.0, rgb(0.95, 0.62, 0.72, 0.16)), (1.0, rgb(0, 0, 0, 0))],
                center: CGPoint(x: 340, y: 690),
                radius: 260
            )

            // Top menu-bar hairline bezel
            let topBar = CGPath(rect: CGRect(x: 100, y: 848, width: 824, height: 76), transform: nil)
            ctx.fillVertical(topBar, [(0, rgb(0.03, 0.03, 0.04, 0.92)), (1, rgb(0.02, 0.02, 0.03, 0.98))])

            // Sculpted obsidian notch island pouring seamlessly from the top edge
            let notch = notchPath(centerX: 512, topY: 924, bodyWidth: 590, height: 292, shoulder: 56, radius: 96)
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: -22), blur: 52, color: black(0.65))
            ctx.addPath(notch)
            ctx.setFillColor(rgb(0.02, 0.02, 0.025))
            ctx.fillPath()
            ctx.restoreGState()

            // Whisper-thin precision specular rim along the island's lower edge
            ctx.saveGState()
            ctx.addPath(notch)
            ctx.setStrokeColor(white(0.18))
            ctx.setLineWidth(3.0)
            ctx.strokePath()
            ctx.restoreGState()

            // Left: mini luminous gradient album tile inside the notch
            let artRect = CGRect(x: 274, y: 692, width: 124, height: 124)
            let artPath = CGPath(roundedRect: artRect, cornerWidth: 30, cornerHeight: 30, transform: nil)
            ctx.fillVertical(artPath, [
                (0.0, rgb(0.62, 0.80, 1.0)),
                (0.55, rgb(0.58, 0.62, 0.98)),
                (1.0, rgb(0.95, 0.62, 0.74)),
            ])
            ctx.saveGState()
            ctx.addPath(artPath)
            ctx.setStrokeColor(white(0.32))
            ctx.setLineWidth(2.5)
            ctx.strokePath()
            ctx.restoreGState()

            // Right: signature 6-bar airy pastel waveform
            let heights: [CGFloat] = [44, 86, 114, 102, 74, 38]
            let opacities: [CGFloat] = [0.74, 0.90, 1.0, 1.0, 0.90, 0.74]
            let barW: CGFloat = 18
            let gap: CGFloat = 14
            let startX: CGFloat = 572
            let centerY: CGFloat = 754
            for i in 0..<heights.count {
                let h = heights[i]
                let x = startX + CGFloat(i) * (barW + gap)
                let rect = CGRect(x: x, y: centerY - h / 2, width: barW, height: h)
                let bar = pill(rect)
                ctx.saveGState()
                ctx.addPath(bar)
                ctx.setFillColor(rgb(0.84, 0.90, 1.0, opacities[i]))
                ctx.fillPath()
                ctx.restoreGState()
            }

            // Lower sleek scrubber bar hinting at expanded media elegance
            let track = pill(CGRect(x: 274, y: 318, width: 476, height: 18))
            ctx.saveGState()
            ctx.addPath(track)
            ctx.setFillColor(white(0.10))
            ctx.fillPath()
            ctx.restoreGState()

            let progress = pill(CGRect(x: 274, y: 318, width: 296, height: 18))
            ctx.fillVertical(progress, [(0, white(0.72)), (1, white(0.52))])

            // Subtle minimal media play glyph centered beneath the notch
            drawMinimalControls(in: ctx, centerX: 512, centerY: 458)
        }

        // Crisp machined inner rim around the whole macOS app tile
        ctx.innerShadow(tile, color: white(0.24), blur: 6, offset: CGSize(width: 0, height: -2))
        ctx.saveGState()
        ctx.addPath(tile)
        ctx.setStrokeColor(white(0.14))
        ctx.setLineWidth(3)
        ctx.strokePath()
        ctx.restoreGState()
    }
}

func drawMinimalControls(in ctx: CGContext, centerX: CGFloat, centerY: CGFloat) {
    // Pause / play-inspired twin rounded bars at low contrast so the notch remains the hero
    let barW: CGFloat = 20
    let barH: CGFloat = 58
    let offset: CGFloat = 20
    for sign in [-1.0, 1.0] as [CGFloat] {
        let r = CGRect(x: centerX + sign * offset - barW / 2, y: centerY - barH / 2, width: barW, height: barH)
        ctx.saveGState()
        ctx.addPath(pill(r))
        ctx.setFillColor(white(0.28))
        ctx.fillPath()
        ctx.restoreGState()
    }
}

/// Concave-shoulder notch shape drawn in CoreGraphics y-up coordinates.
func notchPath(centerX: CGFloat, topY: CGFloat, bodyWidth: CGFloat, height: CGFloat, shoulder: CGFloat, radius: CGFloat) -> CGPath {
    let minX = centerX - bodyWidth / 2 - shoulder
    let maxX = centerX + bodyWidth / 2 + shoulder
    let bottomY = topY - height
    let ks: CGFloat = 0.58
    let kc: CGFloat = 0.62
    let p = CGMutablePath()
    p.move(to: CGPoint(x: minX, y: topY))
    p.addCurve(
        to: CGPoint(x: minX + shoulder, y: topY - shoulder),
        control1: CGPoint(x: minX + shoulder * ks, y: topY),
        control2: CGPoint(x: minX + shoulder, y: topY - shoulder * (1 - ks))
    )
    p.addLine(to: CGPoint(x: minX + shoulder, y: bottomY + radius))
    p.addCurve(
        to: CGPoint(x: minX + shoulder + radius, y: bottomY),
        control1: CGPoint(x: minX + shoulder, y: bottomY + radius * (1 - kc)),
        control2: CGPoint(x: minX + shoulder + radius * (1 - kc), y: bottomY)
    )
    p.addLine(to: CGPoint(x: maxX - shoulder - radius, y: bottomY))
    p.addCurve(
        to: CGPoint(x: maxX - shoulder, y: bottomY + radius),
        control1: CGPoint(x: maxX - shoulder - radius * (1 - kc), y: bottomY),
        control2: CGPoint(x: maxX - shoulder, y: bottomY + radius * (1 - kc))
    )
    p.addLine(to: CGPoint(x: maxX - shoulder, y: topY - shoulder))
    p.addCurve(
        to: CGPoint(x: maxX, y: topY),
        control1: CGPoint(x: maxX - shoulder, y: topY - shoulder * (1 - ks)),
        control2: CGPoint(x: maxX - shoulder * ks, y: topY)
    )
    p.closeSubpath()
    return p
}

// MARK: - Drawing helpers

let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(colorSpace: srgb, components: [r, g, b, a])! }
func white(_ a: CGFloat) -> CGColor { rgb(1, 1, 1, a) }
func black(_ a: CGFloat) -> CGColor { rgb(0, 0, 0, a) }
func pill(_ r: CGRect) -> CGPath { CGPath(roundedRect: r, cornerWidth: min(r.width, r.height) / 2, cornerHeight: min(r.width, r.height) / 2, transform: nil) }

extension CGContext {
    func clipped(_ path: CGPath, _ body: () -> Void) {
        saveGState(); addPath(path); clip(); body(); restoreGState()
    }

    func fillVertical(_ path: CGPath, _ stops: [(CGFloat, CGColor)], top: CGFloat? = nil, bottom: CGFloat? = nil) {
        let b = path.boundingBoxOfPath
        let gradient = CGGradient(colorsSpace: srgb, colors: stops.map(\.1) as CFArray, locations: stops.map(\.0))!
        clipped(path) {
            drawLinearGradient(gradient, start: CGPoint(x: b.midX, y: top ?? b.maxY), end: CGPoint(x: b.midX, y: bottom ?? b.minY),
                               options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
    }

    func fillRadial(_ path: CGPath, _ stops: [(CGFloat, CGColor)], center: CGPoint, radius: CGFloat) {
        let gradient = CGGradient(colorsSpace: srgb, colors: stops.map(\.1) as CFArray, locations: stops.map(\.0))!
        clipped(path) {
            drawRadialGradient(gradient, startCenter: center, startRadius: 0, endCenter: center, endRadius: radius,
                               options: [.drawsAfterEndLocation])
        }
    }

    func innerShadow(_ path: CGPath, color: CGColor, blur: CGFloat, offset: CGSize) {
        clipped(path) {
            setShadow(offset: offset, blur: blur, color: color)
            let ring = CGMutablePath()
            ring.addRect(path.boundingBoxOfPath.insetBy(dx: -400, dy: -400))
            ring.addPath(path)
            addPath(ring)
            setFillColor(black(1))
            fillPath(using: .evenOdd)
        }
    }

    func layer(shadow color: CGColor, blur: CGFloat, offset: CGSize, _ body: () -> Void) {
        saveGState()
        setShadow(offset: offset, blur: blur, color: color)
        beginTransparencyLayer(auxiliaryInfo: nil)
        body()
        endTransparencyLayer()
        restoreGState()
    }
}

func superellipse(in rect: CGRect, exponent n: CGFloat) -> CGPath {
    let path = CGMutablePath()
    let a = rect.width / 2, b = rect.height / 2
    let c = CGPoint(x: rect.midX, y: rect.midY)
    let steps = 720
    for i in 0...steps {
        let t = CGFloat(i) / CGFloat(steps) * 2 * .pi
        let ct = cos(t), st = sin(t)
        let x = c.x + a * copysign(pow(abs(ct), 2 / n), ct)
        let y = c.y + b * copysign(pow(abs(st), 2 / n), st)
        i == 0 ? path.move(to: CGPoint(x: x, y: y)) : path.addLine(to: CGPoint(x: x, y: y))
    }
    path.closeSubpath()
    return path
}

func renderPNG(pixels: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    let context = NSGraphicsContext(bitmapImageRep: rep)!
    let ctx = context.cgContext
    ctx.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
    ctx.setShouldAntialias(true)
    drawIcon(in: ctx)
    context.flushGraphics()
    return rep.representation(using: .png, properties: [:])!
}

let arguments = CommandLine.arguments
let iconset = URL(fileURLWithPath: arguments.count > 1 ? arguments[1] : "build/AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
        try renderPNG(pixels: base * scale).write(to: iconset.appendingPathComponent(name))
    }
}
if arguments.count > 2 {
    try renderPNG(pixels: 1024).write(to: URL(fileURLWithPath: arguments[2]))
}

// Draws Ledge's app icon as an Icon Composer document (Resources/AppIcon.icon), then renders from it the flat
// Resources/AppIcon.icns (for builds without Xcode) and docs/icon.png.
// Usage: swift scripts/make-icon.swift [project root] [folder for a strip of the small sizes and other looks]
// Needs Xcode (for Icon Composer's ictool). build.sh compiles the document with actool.
//
// The idea: the notch itself. A porcelain tile is the display; across its top runs the black bezel, the ledge,
// and from it the island hangs through concave shoulders like the MacBook's. A short aurora waveform plays inside,
// and its light spills softly onto the screen below. Flat, frontal shapes; the system's Liquid Glass adds the
// depth, highlights and shadows, and the dark, clear and tinted looks.
import AppKit

let root = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")
let document = root.appendingPathComponent("Resources/AppIcon.icon")

// MARK: Shapes (1024 canvas, y down; the tile fills the canvas and the system masks it to the squircle)

let center = 512.0
let bezel = 56.0 // the black band across the top, which the island grows out of
let islandWidth = 540.0, islandBottom = 350.0
let shoulder = 48.0, cornerRadius = 128.0

/// The bezel and island as one shape: the band runs past both sides of the canvas, then drops into the island
/// through concave shoulders, down straight sides to a wide rounded base.
func notchPath() -> String {
    let left = center - islandWidth / 2, right = center + islandWidth / 2
    let t = bezel, s = shoulder, r = cornerRadius, bottom = islandBottom
    let k = 0.552 // control length of a Bézier quarter circle
    return """
        M -8 -8 L 1032 -8 L 1032 \(t) L \(right + s) \(t) \
        C \(right + s - s * k) \(t) \(right) \(t + s - s * k) \(right) \(t + s) \
        L \(right) \(bottom - r) \
        C \(right) \(bottom - r + r * k) \(right - r + r * k) \(bottom) \(right - r) \(bottom) \
        L \(left + r) \(bottom) \
        C \(left + r - r * k) \(bottom) \(left) \(bottom - r + r * k) \(left) \(bottom - r) \
        L \(left) \(t + s) \
        C \(left) \(t + s - s * k) \(left - s + s * k) \(t) \(left - s) \(t) \
        L -8 \(t) Z
        """
}

func pill(x: Double, y: Double, width: Double, height: Double) -> String {
    let r = min(width, height) / 2
    return "<rect x=\"\(x)\" y=\"\(y)\" width=\"\(width)\" height=\"\(height)\" rx=\"\(r)\"/>"
}

// Five bars of Ledge's now-playing waveform, centered in the part of the island below the bezel.
let barHeights = [54.0, 104.0, 146.0, 104.0, 54.0]
let barWidth = 32.0, barGap = 24.0
let waveWidth = Double(barHeights.count) * barWidth + Double(barHeights.count - 1) * barGap
let waveLeft = center - waveWidth / 2, waveMidY = (bezel + islandBottom) / 2 + 4

func waveform() -> String {
    barHeights.enumerated().map { i, h in
        pill(x: waveLeft + Double(i) * (barWidth + barGap), y: waveMidY - h / 2, width: barWidth, height: h)
    }.joined()
}

func stops(_ list: [(Double, String)]) -> String {
    list.map { "<stop offset=\"\($0.0)\" stop-color=\"\($0.1)\"/>" }.joined()
}

func svg(_ body: String, _ defs: String = "") -> String {
    "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"1024\" height=\"1024\" viewBox=\"0 0 1024 1024\">"
        + "<defs>\(defs)</defs>\(body)</svg>"
}

let island = svg(
    "<path d=\"\(notchPath())\" fill=\"url(#ink)\"/>",
    "<linearGradient id=\"ink\" x1=\"0\" y1=\"0\" x2=\"0\" y2=\"1\">\(stops([(0, "#16171C"), (1, "#050507")]))</linearGradient>"
)
// One aurora across all five bars, sky blue through periwinkle to rose, rather than one per bar.
let wave = svg(
    "<g fill=\"url(#aurora)\">\(waveform())</g>",
    "<linearGradient id=\"aurora\" gradientUnits=\"userSpaceOnUse\" x1=\"\(waveLeft)\" y1=\"0\" "
        + "x2=\"\(waveLeft + waveWidth)\" y2=\"0\">\(stops([(0, "#9CC8FF"), (0.5, "#A9A2FF"), (1, "#F5A8C8")]))</linearGradient>"
)
// The waveform's light on the screen below the island: a wide, low ellipse of periwinkle warming to rose at its rim.
let glow = svg(
    "<ellipse cx=\"\(center)\" cy=\"\(islandBottom + 20)\" rx=\"480\" ry=\"300\" fill=\"url(#glow)\"/>",
    "<radialGradient id=\"glow\" cx=\"0.5\" cy=\"0.5\" r=\"0.5\">"
        + "<stop offset=\"0\" stop-color=\"#8494FF\" stop-opacity=\"0.62\"/>"
        + "<stop offset=\"0.38\" stop-color=\"#B2A2F7\" stop-opacity=\"0.30\"/>"
        + "<stop offset=\"0.7\" stop-color=\"#F4B4CC\" stop-opacity=\"0.10\"/>"
        + "<stop offset=\"1\" stop-color=\"#F2A9C4\" stop-opacity=\"0\"/></radialGradient>"
)

// MARK: Document

func group(_ file: String, glass: Bool, shadow: Double?) -> [String: Any] {
    ["layers": [["glass": glass, "image-name": file, "name": String(file.dropLast(4))]],
     "lighting": "individual", "specular": glass,
     "shadow": shadow.map { ["kind": "layer-color", "opacity": $0] } ?? ["kind": "none", "opacity": 0],
     "translucency": ["enabled": false, "value": 0]]
}

let assets = ["wave.svg": wave, "island.svg": island, "glow.svg": glow]
// Front to back: the waveform, the island (glass, so its edges catch the light), and the glow (plain light, no glass).
let groups = [
    group("wave.svg", glass: true, shadow: nil),
    group("island.svg", glass: true, shadow: 0.35),
    group("glow.svg", glass: false, shadow: nil),
]

let icon: [String: Any] = [
    // Porcelain: a cool white that greys a touch toward the bottom, so the island is the only dark thing.
    // In Dark Mode the tile turns to a lifted graphite, so the pure-black island still stands out against it.
    "fill-specializations": [
        ["value": ["linear-gradient": ["display-p3:0.992,0.992,1.000,1.000", "display-p3:0.910,0.914,0.940,1.000"]]],
        ["appearance": "dark",
         "value": ["linear-gradient": ["display-p3:0.250,0.255,0.290,1.000", "display-p3:0.150,0.153,0.175,1.000"]]],
    ],
    "groups": groups,
    "supported-platforms": ["squares": ["macOS"]],
]

let fm = FileManager.default
try? fm.removeItem(at: document)
try! fm.createDirectory(at: document.appendingPathComponent("Assets"), withIntermediateDirectories: true)
for (name, content) in assets {
    try! content.write(to: document.appendingPathComponent("Assets/\(name)"), atomically: true, encoding: .utf8)
}
let json = try! JSONSerialization.data(withJSONObject: icon, options: [.prettyPrinted, .sortedKeys])
try! json.write(to: document.appendingPathComponent("icon.json"))

// MARK: Renders

@discardableResult
func run(_ tool: String, _ arguments: [String]) -> String {
    let pipe = Pipe()
    let task = Process()
    task.executableURL = URL(fileURLWithPath: tool)
    task.arguments = arguments
    task.standardOutput = pipe
    try! task.run()
    let output = pipe.fileHandleForReading.readDataToEndOfFile()
    task.waitUntilExit()
    precondition(task.terminationStatus == 0, "\(tool) failed")
    return String(decoding: output, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
}

let ictool = run("/usr/bin/xcode-select", ["-p"]) + "/../Applications/Icon Composer.app/Contents/Executables/ictool"
let scratch = fm.temporaryDirectory.appendingPathComponent("ledge-icon-\(ProcessInfo.processInfo.processIdentifier)")
try! fm.createDirectory(at: scratch, withIntermediateDirectories: true)
defer { try? fm.removeItem(at: scratch) }

/// ictool exports the bare tile edge to edge; a flat .icns sits on the macOS grid instead (an 824 body in a
/// 1024 frame) with the system's soft drop shadow, so it matches the other icons in Finder.
func render(pixels: Int, rendition: String = "Default", to output: URL) {
    let body = Int((Double(pixels) * 824 / 1024).rounded())
    let tile = scratch.appendingPathComponent("tile-\(rendition)-\(body).png")
    run(ictool, [document.path, "--export-image", "--output-file", tile.path, "--platform", "macOS",
                 "--rendition", rendition, "--width", "\(body)", "--height", "\(body)", "--scale", "1"])
    let image = NSImage(contentsOf: tile)!
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let unit = Double(pixels) / 1024
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
    shadow.shadowBlurRadius = 20 * unit
    shadow.shadowOffset = NSSize(width: 0, height: -8 * unit)
    shadow.set()
    let origin = (Double(pixels) - Double(body)) / 2
    image.draw(in: NSRect(x: origin, y: origin, width: Double(body), height: Double(body)))
    NSGraphicsContext.restoreGraphicsState()
    try! rep.representation(using: .png, properties: [:])!.write(to: output)
}

let iconset = scratch.appendingPathComponent("AppIcon.iconset")
try! fm.createDirectory(at: iconset, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    render(pixels: base, to: iconset.appendingPathComponent("icon_\(base)x\(base).png"))
    render(pixels: base * 2, to: iconset.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
run("/usr/bin/iconutil", ["-c", "icns", iconset.path, "-o", root.appendingPathComponent("Resources/AppIcon.icns").path])
let preview = root.appendingPathComponent("docs/icon.png")
try? fm.removeItem(at: preview)
try! fm.copyItem(at: iconset.appendingPathComponent("icon_512x512@2x.png"), to: preview)

// The small sizes plus the dark look, to check the icon still reads in the Dock, in Finder lists and in Dark Mode.
if CommandLine.arguments.count > 2 {
    let strip = URL(fileURLWithPath: CommandLine.arguments[2])
    try? fm.removeItem(at: strip)
    try! fm.copyItem(at: iconset, to: strip)
    for rendition in ["Dark", "ClearLight", "ClearDark", "TintedLight", "TintedDark"] {
        render(pixels: 512, rendition: rendition, to: strip.appendingPathComponent("look-\(rendition).png"))
    }
}
print("wrote \(document.path), Resources/AppIcon.icns and docs/icon.png")

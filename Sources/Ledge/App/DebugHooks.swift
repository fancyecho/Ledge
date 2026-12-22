#if DEBUG
import AppKit
import SwiftUI

/// Lets a script drive Ledge while developing, for screenshots of states that otherwise need the
/// pointer: `swift scripts/poke.swift expand`. Debug builds only.
extension AppDelegate {
    func installDebugHooks() -> NSObjectProtocol {
        DistributedNotificationCenter.default().addObserver(forName: .init("app.ledge.debug"), object: nil, queue: .main) { [weak self] note in
            let command = note.object as? String ?? ""
            MainActor.assumeIsolated { self?.runDebugCommand(command) }
        }
    }

    private func runDebugCommand(_ command: String) {
        let parts = command.split(separator: ":").map(String.init)
        switch parts.first {
        case "expand": island?.expand()
        case "collapse": island?.collapse()
        case "mic": island?.toggleMicMute()
        case "menubar": UserDefaults.standard.set(parts.last != "off", forKey: Pref.showsMenuBarIcon)
        case "settings":
            let tab = parts.dropFirst().first.flatMap { name in SettingsTab.allCases.first { "\($0)" == name } } ?? .general
            showSettings(tab)
        case "drop":
            switch parts.dropFirst().first {
            case "tray": island?.debugDrop(target: .tray)
            case "over", "airdrop": island?.debugDrop(target: .airDrop)
            case "launch": island?.debugDrop(target: .airDrop, launching: true)
            case "end": island?.debugEndDrop()
            default: island?.debugDrop(target: .none)
            }
        case "airdrop":
            switch parts.dropFirst().first {
            case "sent": island?.debugAirDrop(.sent(count: 3))
            case "failed": island?.debugAirDrop(.failed)
            default: island?.debugAirDrop(.sending(label: tr("3 个文件", "3 files")))
            }
        case "snaplevels":
            let out = parts.dropFirst().joined(separator: ":")
            let rows = VStack(alignment: .leading, spacing: 4) {
                ForEach([0.3, 0.625, 0.6875, 0.8125, 0.875, 1.0], id: \.self) { value in
                    HStack(spacing: 24) {
                        LevelBar(hud: LevelHUD(kind: .volume, value: value)).frame(width: 74)
                        LevelBar(hud: LevelHUD(kind: .brightness, value: value)).frame(width: 74)
                    }
                }
            }
            .padding(14)
            .background(Color.black)
            .environment(\.colorScheme, .dark)
            let renderer = ImageRenderer(content: rows)
            renderer.scale = 2
            if let tiff = renderer.nsImage?.tiffRepresentation,
               let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                try? png.write(to: URL(fileURLWithPath: out + "-levels.png"))
            }
        case "closewindows":
            NSApp.windows.filter { $0.isVisible && $0.contentViewController is NSTabViewController }
                .forEach { $0.close() }
        default:
            NSLog("Ledge debug: unknown command \(command)")
        }
    }
}
#endif

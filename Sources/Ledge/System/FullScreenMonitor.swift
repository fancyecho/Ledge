import AppKit
import CoreGraphics
import Observation

/// Detects when a full-screen app or video (native Space full-screen or borderless full-screen)
/// occupies the island's display so the notch can quietly step aside during movies or games.
@Observable
final class FullScreenMonitor {
    private(set) var isFullScreen = false

    @ObservationIgnored var onChange: ((Bool) -> Void)?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var pollTask: Task<Void, Never>?
    @ObservationIgnored private var targetScreenFrame: () -> CGRect = { NSScreen.main?.frame ?? .zero }

    func start(screenFrame: @escaping () -> CGRect) {
        targetScreenFrame = screenFrame
        guard observers.isEmpty else { return }
        let ws = NSWorkspace.shared.notificationCenter
        let names: [NSNotification.Name] = [
            NSWorkspace.activeSpaceDidChangeNotification,
            NSWorkspace.didActivateApplicationNotification,
        ]
        for name in names {
            observers.append(ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            })
        }
        // Lightweight fallback poll catches in-window fullscreen toggles (e.g. HTML5 video) promptly.
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1.5))
                guard let self, !Task.isCancelled else { return }
                self.refresh()
            }
        }
        refresh()
    }

    func stop() {
        let ws = NSWorkspace.shared.notificationCenter
        observers.forEach { ws.removeObserver($0) }
        observers = []
        pollTask?.cancel()
        pollTask = nil
        isFullScreen = false
    }

    func refresh() {
        let detected = Self.detectFullScreen(on: targetScreenFrame())
        guard detected != isFullScreen else { return }
        isFullScreen = detected
        onChange?(detected)
    }

    /// Checks whether the frontmost regular application owns an on-screen layer-0 window that
    /// covers the entire target display. Works without Screen Recording permission.
    static func detectFullScreen(on screenFrame: CGRect) -> Bool {
        guard screenFrame.width > 0, screenFrame.height > 0,
              let frontApp = NSWorkspace.shared.frontmostApplication,
              frontApp.bundleIdentifier != "com.apple.finder" else {
            return false
        }
        let pid = frontApp.processIdentifier
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return false
        }
        // Convert AppKit bottom-left screen origin to CG top-left coordinates using primary screen height.
        let primaryHeight = NSScreen.screens.first?.frame.height ?? screenFrame.height
        let cgScreen = CGRect(
            x: screenFrame.origin.x,
            y: primaryHeight - screenFrame.maxY,
            width: screenFrame.width,
            height: screenFrame.height
        )
        for info in list {
            guard let ownerPID = info[kCGWindowOwnerPID as String] as? pid_t, ownerPID == pid,
                  let layer = info[kCGWindowLayer as String] as? Int, layer == 0,
                  let dict = info[kCGWindowBounds as String] as? [String: Any],
                  let bounds = CGRect(dictionaryRepresentation: dict as CFDictionary) else {
                continue
            }
            let intersection = bounds.intersection(cgScreen)
            if intersection.width >= cgScreen.width - 2 && intersection.height >= cgScreen.height - 2 {
                return true
            }
        }
        return false
    }
}

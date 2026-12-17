import Foundation

/// Decides which banner gets the island when several want it at once.
///
/// What the user just did (a volume key, a mic toggle, an AirDrop) and a low battery always show
/// at once. Anything less urgent waits its turn instead of knocking a more important banner away,
/// and a displaced important banner comes back for the time it had left. Waiting banners go stale:
/// a track change from ten seconds ago isn't news any more.
struct BannerQueue {
    struct Entry: Equatable {
        var banner: IslandBanner
        var seconds: Double
        var queuedAt: TimeInterval
    }

    enum Decision: Equatable {
        /// Take the island now.
        case show
        /// Same kind as what's showing: refresh it in place.
        case update
        /// Something more important is up; queue behind it.
        case wait
    }

    private(set) var waiting: [Entry] = []

    static func priority(of banner: IslandBanner) -> Int {
        switch banner {
        case .level, .mic, .airDrop, .power(.low): 3
        case .power, .device, .tray, .accessibilityLost: 2
        case .route, .update: 1
        case .track: 0
        }
    }

    /// How long a banner may wait before it's no longer worth showing.
    static func shelfLife(of banner: IslandBanner) -> Double {
        switch banner.kind {
        case .track, .route, .level: 4
        case .device, .tray, .mic: 6
        case .power, .airDrop, .accessibilityLost: 10
        case .update: 60
        }
    }

    func decide(incoming: IslandBanner, current: IslandBanner?) -> Decision {
        guard let current else { return .show }
        if current.kind == incoming.kind { return .update }
        return Self.priority(of: incoming) >= Self.priority(of: current) ? .show : .wait
    }

    /// Whether a banner pushed off the island early deserves to come back afterwards. A level HUD
    /// never does: it only ever answers the key that was just pressed.
    static func shouldResume(_ banner: IslandBanner, remaining: Double) -> Bool {
        banner.kind != .level && priority(of: banner) >= 2 && remaining >= 0.8
    }

    /// Queues a banner; a newer one of the same kind replaces the older.
    mutating func enqueue(_ banner: IslandBanner, seconds: Double, at now: TimeInterval) {
        waiting.removeAll { $0.banner.kind == banner.kind }
        waiting.append(Entry(banner: banner, seconds: seconds, queuedAt: now))
    }

    /// The most important banner still fresh, newest first among equals; stale ones are dropped.
    mutating func next(at now: TimeInterval) -> Entry? {
        waiting.removeAll { now - $0.queuedAt > Self.shelfLife(of: $0.banner) }
        guard let index = waiting.indices.max(by: { a, b in
            (Self.priority(of: waiting[a].banner), a) < (Self.priority(of: waiting[b].banner), b)
        }) else { return nil }
        return waiting.remove(at: index)
    }

    mutating func removeAll() {
        waiting.removeAll()
    }
}

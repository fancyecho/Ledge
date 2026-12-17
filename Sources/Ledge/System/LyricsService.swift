import Foundation
import Observation

nonisolated struct LyricLine: Equatable, Sendable {
    var time: Double
    var text: String
}

/// Fetches and parses synchronized LRC lyrics via LRCLIB (universal across Apple Music, Spotify,
/// NetEase, browsers, etc.), with in-memory per-track caching and zero overhead when disabled.
@Observable
final class LyricsService {
    private(set) var lines: [LyricLine] = []
    private(set) var trackIdentity: String?

    @ObservationIgnored private var cache: [String: [LyricLine]] = [:]
    @ObservationIgnored private var fetchTask: Task<Void, Never>?

    var hasLyrics: Bool { !lines.isEmpty }

    func update(for track: MediaTrack?, enabled: Bool) {
        guard enabled, let track, !track.title.isEmpty else {
            fetchTask?.cancel()
            fetchTask = nil
            if !lines.isEmpty { lines = [] }
            trackIdentity = nil
            return
        }
        let identity = track.identity
        guard identity != trackIdentity else { return }
        trackIdentity = identity
        fetchTask?.cancel()

        if let cached = cache[identity] {
            lines = cached
            return
        }
        lines = []
        fetchTask = Task { [weak self] in
            let fetched = await Self.fetch(track: track)
            guard let self, !Task.isCancelled, self.trackIdentity == identity else { return }
            self.cache[identity] = fetched
            self.lines = fetched
        }
    }

    func clear() {
        fetchTask?.cancel()
        fetchTask = nil
        lines = []
        trackIdentity = nil
    }

    /// Returns the active lyric line at `elapsed` seconds (fast binary search).
    func line(at elapsed: Double) -> LyricLine? {
        Self.line(in: lines, at: elapsed)
    }

    nonisolated static func line(in lines: [LyricLine], at elapsed: Double) -> LyricLine? {
        guard !lines.isEmpty else { return nil }
        // Slight 0.25s lead makes lyrics feel crisp right on the beat.
        let t = elapsed + 0.25
        var low = 0
        var high = lines.count - 1
        var best = -1
        while low <= high {
            let mid = (low + high) / 2
            if lines[mid].time <= t {
                best = mid
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        guard best >= 0 else { return nil }
        let candidate = lines[best]
        return candidate.text.isEmpty ? nil : candidate
    }

    /// Parses standard `[MM:SS.xx]` / `[MM:SS.xxx]` LRC format, including multi-timestamp lines.
    nonisolated static func parseLRC(_ lrc: String) -> [LyricLine] {
        var result: [LyricLine] = []
        let pattern = /\[(\d{1,2}):(\d{2})(?:\.(\d{1,3}))?\]/
        for rawLine in lrc.split(whereSeparator: \.isNewline) {
            let line = String(rawLine)
            let matches = line.matches(of: pattern)
            guard !matches.isEmpty else { continue }
            var text = line
            for match in matches.reversed() {
                text.removeSubrange(match.range)
            }
            let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
            for match in matches {
                let minutes = Double(match.output.1) ?? 0
                let seconds = Double(match.output.2) ?? 0
                let fracStr = match.output.3.map(String.init) ?? "0"
                let frac: Double
                switch fracStr.count {
                case 1: frac = (Double(fracStr) ?? 0) / 10
                case 2: frac = (Double(fracStr) ?? 0) / 100
                default: frac = (Double(fracStr) ?? 0) / 1000
                }
                result.append(LyricLine(time: minutes * 60 + seconds + frac, text: cleaned))
            }
        }
        return result.sorted { $0.time < $1.time }
    }

    // MARK: - Networking

    private struct LRCLibRecord: Decodable {
        let syncedLyrics: String?
        let duration: Double?
    }

    private nonisolated static func fetch(track: MediaTrack) async -> [LyricLine] {
        // 1. Direct exact lookup first.
        var getComponents = URLComponents(string: "https://lrclib.net/api/get")!
        var items = [
            URLQueryItem(name: "track_name", value: track.title),
            URLQueryItem(name: "artist_name", value: track.artist),
        ]
        if !track.album.isEmpty { items.append(URLQueryItem(name: "album_name", value: track.album)) }
        if track.duration > 1 { items.append(URLQueryItem(name: "duration", value: String(Int(track.duration.rounded())))) }
        getComponents.queryItems = items

        if let url = getComponents.url,
           let record: LRCLibRecord = await requestJSON(url),
           let synced = record.syncedLyrics, !synced.isEmpty {
            let parsed = parseLRC(synced)
            if !parsed.isEmpty { return parsed }
        }

        // 2. Fallback to fuzzy search when album/duration tags differ (e.g. YouTube/NetEase).
        var searchComponents = URLComponents(string: "https://lrclib.net/api/search")!
        let query = [track.title, track.artist].filter { !$0.isEmpty }.joined(separator: " ")
        searchComponents.queryItems = [URLQueryItem(name: "q", value: query)]
        if let url = searchComponents.url,
           let records: [LRCLibRecord] = await requestJSON(url) {
            let ranked = records
                .filter { ($0.syncedLyrics?.isEmpty == false) }
                .sorted { a, b in
                    guard track.duration > 1 else { return false }
                    let da = abs((a.duration ?? track.duration) - track.duration)
                    let db = abs((b.duration ?? track.duration) - track.duration)
                    return da < db
                }
            if let synced = ranked.first?.syncedLyrics {
                return parseLRC(synced)
            }
        }
        return []
    }

    private nonisolated static func requestJSON<T: Decodable>(_ url: URL) async -> T? {
        var req = URLRequest(url: url, timeoutInterval: 8)
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
        req.setValue("Ledge/\(version) (https://github.com/fancyecho/Ledge)", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await URLSession.shared.data(for: req),
              let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            return nil
        }
        return try? JSONDecoder().decode(T.self, from: data)
    }
}

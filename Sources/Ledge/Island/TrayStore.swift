import AppKit
import Observation
import UniformTypeIdentifiers

/// A file, image, or link temporarily stashed in the notch Tray so it can be dragged out
/// into any app, copied, or AirDropped later.
struct TrayItem: Identifiable {
    var id = UUID()
    let kind: ShareParcel.Kind
    let title: String
    /// Local file URL (original file, or a PNG Ledge saved for a dragged or copied image) or web URL.
    let url: URL
    var thumbnail: NSImage
    /// True when Ledge saved this file itself and deletes it once the item is gone for good.
    let ownsFile: Bool

    var parcel: ShareParcel {
        switch kind {
        case .files:
            ShareParcel(kind: .files, items: [url], fileURLs: [url])
        case .link:
            ShareParcel(kind: .link, items: [url])
        case .image:
            if let image = NSImage(contentsOf: url) {
                ShareParcel(kind: .image, items: [image])
            } else {
                ShareParcel(kind: .files, items: [url], fileURLs: [url])
            }
        }
    }

    func itemProvider() -> NSItemProvider {
        if kind == .link {
            return NSItemProvider(object: url as NSURL)
        }
        return NSItemProvider(contentsOf: url) ?? NSItemProvider(object: url as NSURL)
    }

    /// Still worth keeping: a link, or a file that hasn't been moved or deleted since.
    var isAvailable: Bool {
        kind == .link || FileManager.default.fileExists(atPath: url.path)
    }
}

/// The Tray: up to 8 items dropped onto the left side of the notch.
///
/// It is kept on disk (a small manifest plus the images Ledge saved), so turning the island off,
/// quitting or updating never throws away what someone set aside. Clearing it can be undone for a
/// few seconds before saved images are deleted.
@Observable
final class TrayStore {
    static let maxItems = 8
    static let undoWindow: Duration = .seconds(5)

    /// The app's Tray, kept in Application Support.
    static let shared = TrayStore(directory: defaultDirectory)

    private(set) var items: [TrayItem] = []
    /// What "Clear" just removed, restorable until the undo window closes.
    private(set) var recentlyCleared: [TrayItem]?

    var isEmpty: Bool { items.isEmpty }
    /// Show the Tray's shelf: it has items, or offers to bring back the ones just cleared.
    var showsShelf: Bool { !items.isEmpty || recentlyCleared != nil }

    /// Where the manifest and saved images live; nil keeps everything in memory (tests).
    @ObservationIgnored private let directory: URL?
    @ObservationIgnored private var purgeTask: Task<Void, Never>?

    init(directory: URL? = nil) {
        self.directory = directory
        load()
    }

    nonisolated static var defaultDirectory: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Ledge/Tray", isDirectory: true)
    }

    private var imagesDirectory: URL {
        let dir = directory?.appendingPathComponent("Images", isDirectory: true)
            ?? FileManager.default.temporaryDirectory.appendingPathComponent("LedgeTray", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @discardableResult
    func stash(_ parcel: ShareParcel) -> Int {
        var added: [TrayItem] = []
        switch parcel.kind {
        case .files:
            for url in parcel.fileURLs {
                // Avoid duplicating the exact same file path; bump it to the front instead.
                if let existing = items.firstIndex(where: { $0.url == url }) {
                    let item = items.remove(at: existing)
                    items.insert(item, at: 0)
                    continue
                }
                added.append(TrayItem(kind: .files, title: url.lastPathComponent, url: url, thumbnail: Self.placeholder(for: .files, url: url), ownsFile: false))
            }
        case .link:
            if let url = parcel.items.first as? URL {
                added.append(TrayItem(kind: .link, title: Self.linkTitle(url), url: url, thumbnail: Self.placeholder(for: .link, url: url), ownsFile: false))
            }
        case .image:
            if let image = parcel.items.first as? NSImage, let fileURL = persistImage(image) {
                added.append(TrayItem(kind: .image, title: tr("图片", "Image"), url: fileURL, thumbnail: image, ownsFile: true))
            }
        }

        defer { save() }
        guard !added.isEmpty else { return parcel.count }
        items.insert(contentsOf: added, at: 0)
        trimOverflow()
        upgradeThumbnails(of: added)
        return added.count
    }

    func copyToClipboard(_ item: TrayItem) {
        let board = NSPasteboard.general
        board.clearContents()
        switch item.kind {
        case .files:
            board.writeObjects([item.url as NSURL])
        case .link:
            board.writeObjects([item.url as NSURL])
            board.setString(item.url.absoluteString, forType: .string)
        case .image:
            if let image = NSImage(contentsOf: item.url) {
                board.writeObjects([image])
            } else {
                board.writeObjects([item.url as NSURL])
            }
        }
    }

    func remove(_ id: UUID) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        discard(items.remove(at: idx))
        save()
    }

    /// Empties the Tray at once and for good.
    func clearAll() {
        purgeRecentlyCleared()
        items.forEach(discard)
        items.removeAll()
        save()
    }

    /// Empties the Tray but keeps its items restorable for `undoWindow`.
    func clearWithUndo() {
        guard !items.isEmpty else { return }
        purgeRecentlyCleared()
        recentlyCleared = items
        items.removeAll()
        save()
        purgeTask = Task { [weak self] in
            try? await Task.sleep(for: Self.undoWindow)
            guard !Task.isCancelled else { return }
            self?.purgeRecentlyCleared()
        }
    }

    func undoClear() {
        guard let cleared = recentlyCleared else { return }
        purgeTask?.cancel()
        purgeTask = nil
        recentlyCleared = nil
        items = cleared + items
        trimOverflow()
        save()
    }

    /// Drops files that were moved or deleted since they were stashed.
    func pruneUnavailable() {
        let missing = items.filter { !$0.isAvailable }
        guard !missing.isEmpty else { return }
        items.removeAll { !$0.isAvailable }
        save()
    }

    private func purgeRecentlyCleared() {
        purgeTask?.cancel()
        purgeTask = nil
        guard let cleared = recentlyCleared else { return }
        recentlyCleared = nil
        cleared.forEach(discard)
    }

    private func discard(_ item: TrayItem) {
        if item.ownsFile { try? FileManager.default.removeItem(at: item.url) }
    }

    private func trimOverflow() {
        while items.count > Self.maxItems {
            discard(items.removeLast())
        }
    }

    /// Upgrades file icons to crisp Quick Look thumbnails.
    private func upgradeThumbnails(of fresh: [TrayItem]) {
        let fileItems = fresh.filter { $0.kind == .files }
        guard !fileItems.isEmpty else { return }
        Task { [weak self] in
            for item in fileItems {
                let thumbs = await ParcelThumbnails.load([item.url], size: 80)
                guard let self, let thumb = thumbs.first,
                      let idx = self.items.firstIndex(where: { $0.id == item.id }) else { continue }
                self.items[idx].thumbnail = thumb
            }
        }
    }

    private func persistImage(_ image: NSImage) -> URL? {
        guard let tiff = image.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { return nil }
        let file = imagesDirectory.appendingPathComponent("Ledge-\(UUID().uuidString.prefix(8)).png")
        do {
            try png.write(to: file)
            return file
        } catch {
            return nil
        }
    }

    private static func linkTitle(_ url: URL) -> String {
        url.host(percentEncoded: false).map { $0.hasPrefix("www.") ? String($0.dropFirst(4)) : $0 } ?? url.absoluteString
    }

    private static func placeholder(for kind: ShareParcel.Kind, url: URL) -> NSImage {
        switch kind {
        case .files: NSWorkspace.shared.icon(forFile: url.path)
        case .link: NSImage(systemSymbolName: "link", accessibilityDescription: nil) ?? NSImage()
        case .image: NSImage(contentsOf: url) ?? NSWorkspace.shared.icon(forFile: url.path)
        }
    }

    // MARK: - On disk

    private struct Record: Codable {
        var kind: String
        var title: String
        var url: URL
        var ownsFile: Bool
    }

    private var manifestURL: URL? {
        directory?.appendingPathComponent("Tray.json")
    }

    private func save() {
        guard let directory, let manifestURL else { return }
        let records = items.map { Record(kind: Self.name(of: $0.kind), title: $0.title, url: $0.url, ownsFile: $0.ownsFile) }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try JSONEncoder().encode(records).write(to: manifestURL, options: .atomic)
        } catch {
            NSLog("Ledge: couldn't save the Tray: \(error.localizedDescription)")
        }
    }

    private func load() {
        guard let manifestURL, let data = try? Data(contentsOf: manifestURL),
              let records = try? JSONDecoder().decode([Record].self, from: data) else {
            removeOrphanedImages()
            return
        }
        items = records.compactMap { record in
            guard let kind = Self.kind(named: record.kind) else { return nil }
            let item = TrayItem(kind: kind, title: record.title, url: record.url,
                                thumbnail: Self.placeholder(for: kind, url: record.url), ownsFile: record.ownsFile)
            return item.isAvailable ? item : nil
        }
        removeOrphanedImages()
        upgradeThumbnails(of: items)
    }

    /// Saved images no item points at any more, left by a quit during the undo window.
    private func removeOrphanedImages() {
        guard directory != nil,
              let files = try? FileManager.default.contentsOfDirectory(at: imagesDirectory, includingPropertiesForKeys: nil) else { return }
        let kept = Set(items.filter(\.ownsFile).map { $0.url.standardizedFileURL })
        for file in files where !kept.contains(file.standardizedFileURL) {
            try? FileManager.default.removeItem(at: file)
        }
    }

    private static func name(of kind: ShareParcel.Kind) -> String {
        switch kind {
        case .files: "file"
        case .link: "link"
        case .image: "image"
        }
    }

    private static func kind(named name: String) -> ShareParcel.Kind? {
        switch name {
        case "file": .files
        case "link": .link
        case "image": .image
        default: nil
        }
    }
}

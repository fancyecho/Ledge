import AppKit
import Observation
import UniformTypeIdentifiers

/// A file, image, or link temporarily stashed in the notch Micro-Tray so it can be dragged out
/// into any app, copied, or AirDropped later.
struct TrayItem: Identifiable {
    let id = UUID()
    let kind: ShareParcel.Kind
    let title: String
    /// Local file URL (original file, or a temporary PNG for stashed clipboard/dragged images) or web URL.
    let url: URL
    var thumbnail: NSImage
    /// True when Ledge created a temp cache file for this item and should clean it up on removal.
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
}

/// In-memory Micro-Tray holding up to 8 stashed items dropped onto the left side of the notch.
@Observable
final class TrayStore {
    static let maxItems = 8

    private(set) var items: [TrayItem] = []

    var isEmpty: Bool { items.isEmpty }

    private static var cacheDirectory: URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("LedgeTray", isDirectory: true)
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
                let icon = NSWorkspace.shared.icon(forFile: url.path)
                let item = TrayItem(kind: .files, title: url.lastPathComponent, url: url, thumbnail: icon, ownsFile: false)
                added.append(item)
            }
        case .link:
            if let url = parcel.items.first as? URL {
                let icon = NSImage(systemSymbolName: "link", accessibilityDescription: nil) ?? NSImage()
                let title = url.host(percentEncoded: false).map { $0.hasPrefix("www.") ? String($0.dropFirst(4)) : $0 } ?? url.absoluteString
                added.append(TrayItem(kind: .link, title: title, url: url, thumbnail: icon, ownsFile: false))
            }
        case .image:
            if let image = parcel.items.first as? NSImage, let fileURL = Self.persistImage(image) {
                added.append(TrayItem(kind: .image, title: tr("图片", "Image"), url: fileURL, thumbnail: image, ownsFile: true))
            }
        }

        guard !added.isEmpty else { return parcel.count }
        items.insert(contentsOf: added, at: 0)
        trimOverflow()

        // Upgrade file icons to crisp Quick Look thumbnails asynchronously.
        let fileItems = added.filter { $0.kind == .files }
        if !fileItems.isEmpty {
            Task { [weak self] in
                for item in fileItems {
                    let thumbs = await ParcelThumbnails.load([item.url], size: 80)
                    guard let self, let thumb = thumbs.first,
                          let idx = self.items.firstIndex(where: { $0.id == item.id }) else { continue }
                    self.items[idx].thumbnail = thumb
                }
            }
        }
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
        let item = items.remove(at: idx)
        if item.ownsFile { try? FileManager.default.removeItem(at: item.url) }
    }

    func clearAll() {
        for item in items where item.ownsFile {
            try? FileManager.default.removeItem(at: item.url)
        }
        items.removeAll()
    }

    private func trimOverflow() {
        while items.count > Self.maxItems {
            let dropped = items.removeLast()
            if dropped.ownsFile { try? FileManager.default.removeItem(at: dropped.url) }
        }
    }

    private static func persistImage(_ image: NSImage) -> URL? {
        guard let tiff = image.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { return nil }
        let file = cacheDirectory.appendingPathComponent("Ledge-\(UUID().uuidString.prefix(8)).png")
        do {
            try png.write(to: file)
            return file
        } catch {
            return nil
        }
    }
}

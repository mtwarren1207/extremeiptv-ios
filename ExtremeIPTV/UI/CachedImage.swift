import CryptoKit
import ImageIO
import SwiftUI
import UIKit

/// Downloads logos and posters once, keeps them on the phone, and shrinks them to the size they are
/// shown at (a 2000-pixel poster shown as a small tile wastes memory). Fast on cellular after the first time.
final class ImageLoader {
    static let shared = ImageLoader()

    private let memory = NSCache<NSString, UIImage>()
    private let session: URLSession
    let folder: URL

    private init() {
        memory.totalCostLimit = 80 * 1024 * 1024
        let cfg = URLSessionConfiguration.default
        cfg.urlCache = nil                       // the app keeps its own files (most IPTV servers send no cache rules)
        cfg.timeoutIntervalForRequest = 20
        cfg.httpMaximumConnectionsPerHost = 6
        session = URLSession(configuration: cfg)
        folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("images", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    private func key(_ url: URL, _ maxPixel: CGFloat) -> NSString {
        "\(Int(maxPixel))|\(url.absoluteString)" as NSString
    }

    private func file(_ url: URL) -> URL {
        let hash = SHA256.hash(data: Data(url.absoluteString.utf8)).map { String(format: "%02x", $0) }.joined()
        return folder.appendingPathComponent(hash)
    }

    /// Already in memory (no waiting)
    func cached(_ url: URL, maxPixel: CGFloat) -> UIImage? {
        memory.object(forKey: key(url, maxPixel))
    }

    /// From memory, then the phone, then the internet
    func load(_ url: URL, maxPixel: CGFloat) async -> UIImage? {
        let k = key(url, maxPixel)
        if let m = memory.object(forKey: k) { return m }
        let path = file(url)
        var image: UIImage?
        if let data = try? Data(contentsOf: path) {
            image = ImageLoader.downsample(data, maxPixel: maxPixel)
        }
        if image == nil {
            guard let result = try? await session.data(from: url) else { return nil }
            let (data, response) = result
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) { return nil }
            guard let img = ImageLoader.downsample(data, maxPixel: maxPixel) else { return nil }
            try? data.write(to: path, options: .atomic)
            image = img
        }
        if let image {
            let cost = Int(image.size.width * image.size.height * image.scale * image.scale * 4)
            memory.setObject(image, forKey: k, cost: cost)
        }
        return image
    }

    static func downsample(_ data: Data, maxPixel: CGFloat) -> UIImage? {
        guard let src = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else {
            return nil
        }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        return UIImage(cgImage: cg)
    }

    /// Size of the saved pictures, in bytes
    func diskUsage() -> Int {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return files.reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
    }

    func clearAll() {
        memory.removeAllObjects()
        try? FileManager.default.removeItem(at: folder)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    /// Keeps the picture folder under `limit` bytes by deleting the oldest files (run at start-up)
    func trim(limit: Int = 300 * 1024 * 1024) {
        let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey]
        guard let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys) else { return }
        var entries = files.compactMap { url -> (URL, Int, Date)? in
            guard let v = try? url.resourceValues(forKeys: Set(keys)) else { return nil }
            return (url, v.fileSize ?? 0, v.contentModificationDate ?? .distantPast)
        }
        var total = entries.reduce(0) { $0 + $1.1 }
        guard total > limit else { return }
        entries.sort { $0.2 < $1.2 }
        for (url, size, _) in entries where total > limit * 8 / 10 {
            try? FileManager.default.removeItem(at: url)
            total -= size
        }
    }
}

/// A logo or poster from the internet, with a placeholder while it loads or if there is none
struct CachedImage: View {
    let url: URL?
    var maxPixel: CGFloat = 300
    var contentMode: ContentMode = .fill
    var placeholderIcon = "photo"

    @State private var image: UIImage?

    init(url: URL?, maxPixel: CGFloat = 300, contentMode: ContentMode = .fill, placeholderIcon: String = "photo") {
        self.url = url
        self.maxPixel = maxPixel
        self.contentMode = contentMode
        self.placeholderIcon = placeholderIcon
        _image = State(initialValue: url.flatMap { ImageLoader.shared.cached($0, maxPixel: maxPixel) })
    }

    var body: some View {
        Color.xRaised
            .overlay {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .aspectRatio(contentMode: contentMode)
                } else {
                    Image(systemName: placeholderIcon)
                        .font(.title3)
                        .foregroundStyle(Color.xDim)
                }
            }
            .clipped()
            .task(id: url) {
                guard let url else { image = nil; return }
                if let m = ImageLoader.shared.cached(url, maxPixel: maxPixel) { image = m; return }
                image = nil
                image = await ImageLoader.shared.load(url, maxPixel: maxPixel)
            }
    }
}

import AppKit
import ImageIO
import QuickLookThumbnailing
import SwiftUI

final class ThumbnailCache: @unchecked Sendable {
    static let shared = ThumbnailCache()
    private let cache = NSCache<NSString, NSImage>()

    private init() {
        cache.countLimit = 600
    }

    func image(for key: String) -> NSImage? {
        cache.object(forKey: key as NSString)
    }

    func insert(_ image: NSImage, for key: String) {
        cache.setObject(image, forKey: key as NSString)
    }
}

/// Compact 38x38 thumbnail for List rows.
struct ThumbnailView: View {
    let url: URL
    let revision: Int

    @State private var image: NSImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color(nsColor: .quaternaryLabelColor).opacity(0.18))

            if let image {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .padding(2)
            } else {
                Image(systemName: "photo")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 38, height: 38)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.5)
        )
        .task(id: "\(url.path)#\(revision)#sm") {
            self.image = await ThumbnailLoader.load(url: url, revision: revision, maxPointSize: 56, highQuality: false)
        }
    }
}

/// High-resolution Retina preview thumbnail for Grid cards.
struct GridPreviewThumbnailView: View {
    let url: URL
    let revision: Int

    @State private var image: NSImage?

    var body: some View {
        ZStack {
            GridCheckerboardBackdrop()

            if let image {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .padding(8)
                    .shadow(color: .black.opacity(0.08), radius: 4, x: 0, y: 1)
            } else {
                Image(systemName: "photo")
                    .font(.system(size: 26, weight: .light))
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 138)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.6)
        )
        .task(id: "\(url.path)#\(revision)#lg") {
            self.image = await ThumbnailLoader.load(url: url, revision: revision, maxPointSize: 260, highQuality: true)
        }
    }
}

private enum ThumbnailLoader {
    @MainActor
    static func load(url: URL, revision: Int, maxPointSize: CGFloat, highQuality: Bool) async -> NSImage? {
        let tier = highQuality ? "lg" : "sm"
        let cacheKey = "\(url.path)#\(revision)#\(tier)"
        if let cached = ThumbnailCache.shared.image(for: cacheKey) {
            return cached
        }
        guard FileManager.default.fileExists(atPath: url.path) else {
            return nil
        }

        let scale = NSScreen.main?.backingScaleFactor ?? 2.0
        let maxPixel = Int((maxPointSize * scale).rounded())
        let isSVG = url.pathExtension.lowercased() == "svg"

        // 1. Fast, deterministic in-process ImageIO hardware decode for PNG / JPEG / WebP (1-3 ms, zero XPC stalls)
        if !isSVG {
            let decoded: NSImage? = await Task.detached(priority: .userInitiated) {
                guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else {
                    return nil
                }
                let opts: [CFString: Any] = [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceShouldCacheImmediately: true,
                    kCGImageSourceThumbnailMaxPixelSize: maxPixel
                ]
                guard let cgImg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else {
                    return nil
                }
                return NSImage(cgImage: cgImg, size: NSSize(width: cgImg.width, height: cgImg.height))
            }.value

            if let decoded {
                ThumbnailCache.shared.insert(decoded, for: cacheKey)
                return decoded
            }
        }

        // 2. Vector SVG & fallback formats: prefer AppKit native CoreSVG (`NSImage`) first so third-party
        //    QuickLook code/XML extensions never hijack SVG vector thumbnails.
        if isSVG, let direct = NSImage(contentsOf: url) {
            ThumbnailCache.shared.insert(direct, for: cacheKey)
            return direct
        }

        let req = QLThumbnailGenerator.Request(
            fileAt: url,
            size: CGSize(width: maxPointSize, height: maxPointSize),
            scale: scale,
            representationTypes: highQuality ? .all : .thumbnail
        )
        if let rep = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: req) {
            let nsImg = rep.nsImage
            ThumbnailCache.shared.insert(nsImg, for: cacheKey)
            return nsImg
        }

        if let direct = NSImage(contentsOf: url) {
            ThumbnailCache.shared.insert(direct, for: cacheKey)
            return direct
        }
        return nil
    }
}

private struct GridCheckerboardBackdrop: View {
    var body: some View {
        Canvas { ctx, size in
            let cell: CGFloat = 10
            let light = Color.primary.opacity(0.02)
            let dark = Color.primary.opacity(0.052)
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(light))

            let cols = Int(ceil(size.width / cell))
            let rows = Int(ceil(size.height / cell))
            var path = Path()
            for r in 0..<rows {
                for c in 0..<cols where (r + c).isMultiple(of: 2) {
                    path.addRect(CGRect(x: CGFloat(c) * cell, y: CGFloat(r) * cell, width: cell, height: cell))
                }
            }
            ctx.fill(path, with: .color(dark))
        }
    }
}

import AppKit
import AVFoundation
import ImageIO
import UniformTypeIdentifiers

/// サイドバーの素材一覧に出すサムネイル。ファイルごとに 1 度だけ作ってキャッシュする。
@MainActor
final class ThumbnailStore {
    static let shared = ThumbnailStore()
    private var cache: [URL: NSImage] = [:]
    private let maxPixelSize = 160

    func cached(for url: URL) -> NSImage? {
        cache[url]
    }

    func load(for url: URL) async -> NSImage? {
        if let image = cache[url] { return image }
        let size = maxPixelSize
        let cgImage: CGImage? = await Task.detached(priority: .utility) {
            Self.generate(url: url, maxPixelSize: size)
        }.value
        guard let cgImage else { return nil }
        let image = NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
        cache[url] = image
        return image
    }

    nonisolated private static func generate(url: URL, maxPixelSize: Int) -> CGImage? {
        if UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true {
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
                kCGImageSourceCreateThumbnailWithTransform: true,
            ]
            return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        }
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maxPixelSize, height: maxPixelSize)
        return try? generator.copyCGImage(at: CMTime(seconds: 0.5, preferredTimescale: 600), actualTime: nil)
    }
}

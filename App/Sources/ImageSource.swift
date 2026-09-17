import Foundation
import Metal
import MetalKit
import UniformTypeIdentifiers

enum ImageSourceError: LocalizedError {
    case fileNotFound(URL)
    case unsupportedType(URL)

    var errorDescription: String? {
        switch self {
        case .fileNotFound(let url):
            return String(localized: "File not found: \(url.path)")
        case .unsupportedType(let url):
            return String(localized: "Cannot open as an image: \(url.lastPathComponent)")
        }
    }
}

/// 静止画。読み込み時に 1 度だけテクスチャにする。
@MainActor
final class ImageSource: FileBackedSource {
    let url: URL
    var displayName: String { url.lastPathComponent }
    let isLive = false

    private let texture: MTLTexture

    init(url: URL, device: MTLDevice) throws {
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw ImageSourceError.fileNotFound(url)
        }
        guard let type = UTType(filenameExtension: url.pathExtension), type.conforms(to: .image) else {
            throw ImageSourceError.unsupportedType(url)
        }
        self.url = url

        let loader = MTKTextureLoader(device: device)
        // 動画と同じく sRGB の変換はかけず、原点を左上に揃える
        let options: [MTKTextureLoader.Option: Any] = [
            .SRGB: false,
            .origin: MTKTextureLoader.Origin.topLeft,
            .textureUsage: MTLTextureUsage.shaderRead.rawValue,
            .textureStorageMode: MTLStorageMode.private.rawValue,
        ]
        texture = try loader.newTexture(URL: url, options: options)
        texture.label = url.lastPathComponent
    }

    func currentTexture() -> MTLTexture? {
        texture
    }
}

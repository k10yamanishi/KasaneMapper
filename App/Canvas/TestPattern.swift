import Metal

enum TestPatternError: Error {
    case textureCreationFailed
}

/// 位置合わせ用のテストパターンを CPU で生成する。
///
/// - 8x8 のチェッカー
/// - 4 隅に色付きマーカー (左上 赤、右上 緑、右下 青、左下 黄) で向きが分かる
/// - 中央に十字線
enum TestPattern {
    static func makeTexture(device: MTLDevice, size: Int) throws -> MTLTexture {
        let texture = try makeEmptyTexture(device: device, width: size, height: size)
        let pixels = makePixels(size: size)
        upload(pixels, to: texture, width: size, height: size)
        return texture
    }

    /// 書き込み可能な空の BGRA テクスチャ。
    static func makeEmptyTexture(device: MTLDevice, width: Int, height: Int) throws -> MTLTexture {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm,
            width: width,
            height: height,
            mipmapped: false
        )
        descriptor.usage = [.shaderRead]
        descriptor.storageMode = .shared

        guard let texture = device.makeTexture(descriptor: descriptor) else {
            throw TestPatternError.textureCreationFailed
        }
        texture.label = "Test pattern"
        return texture
    }

    /// BGRA8 のピクセル列を CPU で生成する。
    static func makePixels(size: Int) -> [UInt8] {
        var pixels = [UInt8](repeating: 0, count: size * size * 4)
        let cell = size / 8
        let marker = size / 8
        let crossHalfWidth = max(1, size / 256)

        for y in 0..<size {
            for x in 0..<size {
                let checker = ((x / cell) + (y / cell)) % 2 == 0
                var (r, g, b): (UInt8, UInt8, UInt8) = checker ? (235, 235, 235) : (70, 70, 70)

                let inLeft = x < marker
                let inRight = x >= size - marker
                let inTop = y < marker
                let inBottom = y >= size - marker
                if inTop && inLeft { (r, g, b) = (230, 50, 50) }
                else if inTop && inRight { (r, g, b) = (50, 200, 80) }
                else if inBottom && inRight { (r, g, b) = (60, 110, 240) }
                else if inBottom && inLeft { (r, g, b) = (240, 210, 40) }

                let center = size / 2
                if abs(x - center) < crossHalfWidth || abs(y - center) < crossHalfWidth {
                    (r, g, b) = (255, 120, 0)
                }

                let i = (y * size + x) * 4
                pixels[i] = b
                pixels[i + 1] = g
                pixels[i + 2] = r
                pixels[i + 3] = 255
            }
        }
        return pixels
    }

    static func upload(_ pixels: [UInt8], to texture: MTLTexture, width: Int, height: Int) {
        pixels.withUnsafeBytes { buffer in
            texture.replace(
                region: MTLRegionMake2D(0, 0, width, height),
                mipmapLevel: 0,
                withBytes: buffer.baseAddress!,
                bytesPerRow: width * 4
            )
        }
    }
}

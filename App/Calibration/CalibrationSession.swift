import AppKit
import CoreVideo
import KasaneCore

/// カメラ校正の 1 回分: グレイコードの縞を出力に映し、カメラで撮り、カメラ画素 → プロジェクター画素の対応を復元する。
///
/// 手順は Lightform や procam-calibration と同じ古典的な構造化光。専用機材は要らず、Web カメラ / iPhone (連係カメラ) で足りる。
@MainActor
final class CalibrationSession {
    struct Result {
        /// カメラ画像 (縮小したグレースケール)。表示用に白パターンの撮影を使う。
        let width: Int
        let height: Int
        let gray: [UInt8]
        /// カメラ画素ごとのプロジェクター座標。届いていない画素は -1。
        let projectorX: [Int32]
        let projectorY: [Int32]
        let projectorWidth: Int
        let projectorHeight: Int

        /// クリックした位置の周りの有効な画素の中央値。
        func projectorPoint(atCameraX x: Int, y: Int, radius: Int = 4) -> (x: Int, y: Int)? {
            var xs: [Int32] = []
            var ys: [Int32] = []
            for dy in -radius...radius {
                for dx in -radius...radius {
                    let cx = x + dx, cy = y + dy
                    guard cx >= 0, cy >= 0, cx < width, cy < height else { continue }
                    let index = cy * width + cx
                    guard projectorX[index] >= 0, projectorY[index] >= 0 else { continue }
                    xs.append(projectorX[index])
                    ys.append(projectorY[index])
                }
            }
            guard xs.count >= 3 else { return nil }
            xs.sort()
            ys.sort()
            return (Int(xs[xs.count / 2]), Int(ys[ys.count / 2]))
        }

        func cgImage() -> CGImage? {
            let data = Data(gray)
            guard let provider = CGDataProvider(data: data as CFData) else { return nil }
            return CGImage(
                width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: 0),
                provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent
            )
        }
    }

    enum Failure: LocalizedError {
        case noCameraFrame
        case cancelled
        var errorDescription: String? {
            switch self {
            case .noCameraFrame: return L("No frames arrived from the camera.")
            case .cancelled: return L("Calibration was cancelled.")
            }
        }
    }

    private let camera: CameraSource
    private let output: OutputWindowController
    private let projectorWidth: Int
    private let projectorHeight: Int
    /// 撮影時のカメラ画像の縮小率。
    private let downscale = 2
    /// パターンを切り替えてから撮るまでの待ち (カメラの露出が落ち着くまで)。
    private let settle: Duration = .milliseconds(350)

    init(camera: CameraSource, output: OutputWindowController, projectorWidth: Int, projectorHeight: Int) {
        self.camera = camera
        self.output = output
        self.projectorWidth = projectorWidth
        self.projectorHeight = projectorHeight
    }

    /// 全パターンを映して撮り、対応を復元する。`progress` には「n / total」を渡す。
    func run(progress: @MainActor (Int, Int) -> Void) async throws -> Result {
        let bitsX = GrayCode.bitCount(for: projectorWidth)
        let bitsY = GrayCode.bitCount(for: projectorHeight)
        let total = 2 + bitsX * 2 + bitsY * 2
        var step = 0

        defer { output.showCalibrationImage(nil) }

        func capture(_ image: NSImage) async throws -> Frame {
            output.showCalibrationImage(image)
            try await Task.sleep(for: settle)
            try Task.checkCancellation()
            guard let buffer = camera.copyLatestPixelBuffer(), let frame = Frame(pixelBuffer: buffer, downscale: downscale) else {
                throw Failure.noCameraFrame
            }
            step += 1
            progress(step, total)
            return frame
        }

        let white = try await capture(Self.solidImage(white: true))
        let black = try await capture(Self.solidImage(white: false))
        var xPatterns: [(Frame, Frame)] = []
        for bit in 0..<bitsX {
            let bright = try await capture(Self.stripeImage(horizontalAxis: true, bit: bit, bitCount: bitsX, size: projectorWidth, inverted: false))
            let dark = try await capture(Self.stripeImage(horizontalAxis: true, bit: bit, bitCount: bitsX, size: projectorWidth, inverted: true))
            xPatterns.append((bright, dark))
        }
        var yPatterns: [(Frame, Frame)] = []
        for bit in 0..<bitsY {
            let bright = try await capture(Self.stripeImage(horizontalAxis: false, bit: bit, bitCount: bitsY, size: projectorHeight, inverted: false))
            let dark = try await capture(Self.stripeImage(horizontalAxis: false, bit: bit, bitCount: bitsY, size: projectorHeight, inverted: true))
            yPatterns.append((bright, dark))
        }

        return Self.decode(white: white, black: black, xPatterns: xPatterns, yPatterns: yPatterns, projectorWidth: projectorWidth, projectorHeight: projectorHeight)
    }

    // MARK: - Patterns

    private static func solidImage(white: Bool) -> NSImage {
        let image = NSImage(size: NSSize(width: 2, height: 2))
        image.lockFocus()
        (white ? NSColor.white : NSColor.black).setFill()
        NSRect(x: 0, y: 0, width: 2, height: 2).fill()
        image.unlockFocus()
        return image
    }

    /// 1 ビット分の縞。横方向の縞は幅 `size` × 高さ 1 の画像を縦に引き伸ばして映す (縦方向はその逆)。
    private static func stripeImage(horizontalAxis: Bool, bit: Int, bitCount: Int, size: Int, inverted: Bool) -> NSImage {
        var bytes = [UInt8](repeating: 0, count: size)
        for position in 0..<size {
            let bright = GrayCode.isBright(position: position, bit: bit, bitCount: bitCount) != inverted
            bytes[position] = bright ? 255 : 0
        }
        let width = horizontalAxis ? size : 1
        let height = horizontalAxis ? 1 : size
        let data = Data(bytes)
        guard let provider = CGDataProvider(data: data as CFData),
              let cgImage = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width,
                                    space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: 0),
                                    provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        else { return solidImage(white: false) }
        return NSImage(cgImage: cgImage, size: NSSize(width: width, height: height))
    }

    // MARK: - Decoding

    /// カメラ画像 (縮小グレースケール)。
    struct Frame {
        let width: Int
        let height: Int
        let gray: [UInt8]

        init?(pixelBuffer: CVPixelBuffer, downscale: Int) {
            guard CVPixelBufferGetPixelFormatType(pixelBuffer) == kCVPixelFormatType_32BGRA else { return nil }
            CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
            defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }
            guard let base = CVPixelBufferGetBaseAddress(pixelBuffer) else { return nil }
            let sourceWidth = CVPixelBufferGetWidth(pixelBuffer)
            let sourceHeight = CVPixelBufferGetHeight(pixelBuffer)
            let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
            width = sourceWidth / downscale
            height = sourceHeight / downscale
            var gray = [UInt8](repeating: 0, count: width * height)
            let pixels = base.assumingMemoryBound(to: UInt8.self)
            for y in 0..<height {
                let row = pixels + y * downscale * bytesPerRow
                for x in 0..<width {
                    let p = row + x * downscale * 4
                    let luminance = (Int(p[2]) * 299 + Int(p[1]) * 587 + Int(p[0]) * 114) / 1000
                    gray[y * width + x] = UInt8(min(luminance, 255))
                }
            }
            self.gray = gray
        }
    }

    private static func decode(white: Frame, black: Frame, xPatterns: [(Frame, Frame)], yPatterns: [(Frame, Frame)],
                               projectorWidth: Int, projectorHeight: Int) -> Result {
        let count = white.width * white.height
        var projectorX = [Int32](repeating: -1, count: count)
        var projectorY = [Int32](repeating: -1, count: count)
        let minimumContrast = 40
        let minimumBitDifference = 6
        for index in 0..<count {
            guard Int(white.gray[index]) - Int(black.gray[index]) >= minimumContrast else { continue }
            var xBits: [Bool] = []
            var valid = true
            for (bright, dark) in xPatterns {
                let difference = Int(bright.gray[index]) - Int(dark.gray[index])
                if abs(difference) < minimumBitDifference { valid = false; break }
                xBits.append(difference > 0)
            }
            guard valid else { continue }
            var yBits: [Bool] = []
            for (bright, dark) in yPatterns {
                let difference = Int(bright.gray[index]) - Int(dark.gray[index])
                if abs(difference) < minimumBitDifference { valid = false; break }
                yBits.append(difference > 0)
            }
            guard valid else { continue }
            let x = GrayCode.position(fromBits: xBits)
            let y = GrayCode.position(fromBits: yBits)
            guard x < projectorWidth, y < projectorHeight else { continue }
            projectorX[index] = Int32(x)
            projectorY[index] = Int32(y)
        }
        return Result(width: white.width, height: white.height, gray: white.gray, projectorX: projectorX, projectorY: projectorY,
                      projectorWidth: projectorWidth, projectorHeight: projectorHeight)
    }
}

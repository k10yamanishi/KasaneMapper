import AppKit
import Metal
import Syphon

/// 動作確認用の Syphon サーバー。テストパターンの上を帯が流れる映像を 30fps で配信する。
///
/// 他アプリの Syphon 入力を試すときや、自分自身の Syphon 入力を試すときに使う。
@MainActor
final class SyphonTestServer: NSObject {
    static let serverName = "Test Pattern"

    private let server: SyphonMetalServer
    private let commandQueue: MTLCommandQueue
    private let texture: MTLTexture
    private let basePixels: [UInt8]
    private let size = 512
    private var frame = 0
    private var timer: Timer?

    init?(device: MTLDevice) {
        guard let queue = device.makeCommandQueue(),
              let texture = try? TestPattern.makeEmptyTexture(device: device, width: size, height: size)
        else { return nil }
        server = SyphonMetalServer(name: Self.serverName, device: device, options: nil)
        commandQueue = queue
        self.texture = texture
        basePixels = TestPattern.makePixels(size: size)
        super.init()

        timer = Timer.scheduledTimer(
            timeInterval: 1.0 / 30.0,
            target: self,
            selector: #selector(publishFrame),
            userInfo: nil,
            repeats: true
        )
        publishFrame()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        server.stop()
    }

    @objc private func publishFrame() {
        frame += 1
        var pixels = basePixels

        // マゼンタの縦帯を左から右へ流す。動いていれば配信が生きていると分かる。
        let barWidth = 24
        let barX = (frame * 6) % size
        for y in 0..<size {
            for x in barX..<min(barX + barWidth, size) {
                let i = (y * size + x) * 4
                pixels[i] = 220     // B
                pixels[i + 1] = 40  // G
                pixels[i + 2] = 230 // R
            }
        }
        TestPattern.upload(pixels, to: texture, width: size, height: size)

        guard let commandBuffer = commandQueue.makeCommandBuffer() else { return }
        server.publishFrameTexture(
            texture,
            on: commandBuffer,
            imageRegion: NSRect(x: 0, y: 0, width: size, height: size),
            flipped: false
        )
        commandBuffer.commit()
        // 次のフレームで CPU からテクスチャを書き換えるので、コピーの完了を待つ。
        commandBuffer.waitUntilCompleted()
    }
}

import AppKit
import Metal
import Syphon

/// 出力ウィンドウの絵を Syphon で他のアプリへ渡す。
@MainActor
final class SyphonOutputServer {
    private let server: SyphonMetalServer

    init(name: String, device: MTLDevice) {
        server = SyphonMetalServer(name: name, device: device, options: nil)
    }

    var hasClients: Bool { server.hasClients }

    /// 描画済みのテクスチャを同じコマンドバッファでコピーして配信する。commit の前に呼ぶ。
    func publish(_ texture: MTLTexture, on commandBuffer: MTLCommandBuffer) {
        server.publishFrameTexture(
            texture,
            on: commandBuffer,
            imageRegion: NSRect(x: 0, y: 0, width: texture.width, height: texture.height),
            flipped: false
        )
    }

    func stop() {
        server.stop()
    }
}

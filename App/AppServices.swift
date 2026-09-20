import Metal

enum AppServicesError: Error {
    case metalUnavailable
}

/// アプリ全体で共有する Metal まわりの部品。起動時に AppDelegate が 1 度だけ作る。
@MainActor
final class AppServices {
    static var shared: AppServices!

    let device: MTLDevice
    let renderer: QuadRenderer
    /// マスクのカバレッジを GPU で描く。描画と同じキューを使う。
    let maskRenderer: MaskRenderer
    /// 位置合わせ用パターン。静的なので全書類で共有する。
    let testPatternSource: TestPatternSource
    /// 内蔵の生成素材を描く。
    let generatorRenderer: GeneratorRenderer

    init() throws {
        guard let device = MTLCreateSystemDefaultDevice() else {
            throw AppServicesError.metalUnavailable
        }
        self.device = device
        renderer = try QuadRenderer(device: device, pixelFormat: .bgra8Unorm)
        maskRenderer = try MaskRenderer(device: device, commandQueue: renderer.commandQueue)
        testPatternSource = try TestPatternSource(device: device)
        generatorRenderer = try GeneratorRenderer(device: device, commandQueue: renderer.commandQueue)
    }
}

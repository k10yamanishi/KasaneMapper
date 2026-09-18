import Metal
import Syphon

/// 他アプリの Syphon サーバーからフレームを受け取る。
///
/// Metal 製サーバーなら向きはそのまま届く。OpenGL 製サーバーは上下が逆になることがあるので、
/// その場合は Source > Flip Vertically で反転する。
@MainActor
final class SyphonSource: TextureSource {
    let serverDescription: [String: Any]
    let displayName: String
    let isLive = true

    private let client: SyphonMetalClient
    private var lastTexture: MTLTexture?

    init?(serverDescription: [String: Any], device: MTLDevice) {
        let client = SyphonMetalClient(
            serverDescription: serverDescription,
            device: device,
            options: nil,
            newFrameHandler: nil
        )
        guard client.isValid else { return nil }
        self.client = client
        self.serverDescription = serverDescription
        displayName = Self.displayName(for: serverDescription)
    }

    /// サーバーが生きているか。相手アプリが終了すると false になる。
    var isConnected: Bool { client.isValid }

    func advanceFrame() -> Bool {
        guard client.hasNewFrame || lastTexture == nil, let texture = client.newFrameImage() else { return false }
        lastTexture = texture
        return true
    }

    func currentTexture() -> MTLTexture? {
        lastTexture
    }

    func stop() {
        client.stop()
        lastTexture = nil
    }

    static func displayName(for description: [String: Any]) -> String {
        let app = description[SyphonServerDescriptionAppNameKey] as? String ?? "Syphon"
        let name = description[SyphonServerDescriptionNameKey] as? String ?? ""
        return name.isEmpty ? app : "\(app) – \(name)"
    }

    static func uuid(of description: [String: Any]) -> String? {
        description[SyphonServerDescriptionUUIDKey] as? String
    }
}

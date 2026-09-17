import Foundation

/// 出力先ディスプレイ (= プロジェクター)。
public struct OutputDisplay: Codable, Identifiable, Sendable, Equatable {
    public var id: UUID
    public var name: String
    /// macOS が付けるディスプレイ UUID。再接続時の照合に使う。未割り当てなら nil。
    public var displayUUID: String?
    public var pixelWidth: Int
    public var pixelHeight: Int

    public init(
        id: UUID = UUID(),
        name: String,
        displayUUID: String? = nil,
        pixelWidth: Int,
        pixelHeight: Int
    ) {
        self.id = id
        self.name = name
        self.displayUUID = displayUUID
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
    }
}

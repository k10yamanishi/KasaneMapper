import Foundation

/// 出力先ディスプレイ (= プロジェクター)。
///
/// 書類に登録された出力。`isEnabled` が true のときだけ全画面ウィンドウを開く。
/// 登録は残したまま表示だけ止められるので、プロジェクターを一時的に外しても割り当てが消えない。
public struct OutputDisplay: Codable, Identifiable, Sendable, Equatable {
    public var id: UUID
    public var name: String
    /// macOS が付けるディスプレイ UUID。再接続時の照合に使う。未割り当てなら nil。
    public var displayUUID: String?
    public var pixelWidth: Int
    public var pixelHeight: Int
    /// 全画面ウィンドウを開いているか。
    public var isEnabled: Bool

    public init(
        id: UUID = UUID(),
        name: String,
        displayUUID: String? = nil,
        pixelWidth: Int,
        pixelHeight: Int,
        isEnabled: Bool = true
    ) {
        self.id = id
        self.name = name
        self.displayUUID = displayUUID
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.isEnabled = isEnabled
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, displayUUID, pixelWidth, pixelHeight, isEnabled
    }

    /// 古い書類には isEnabled が無いので、登録されていれば表示中とみなす。
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        displayUUID = try container.decodeIfPresent(String.self, forKey: .displayUUID)
        pixelWidth = try container.decode(Int.self, forKey: .pixelWidth)
        pixelHeight = try container.decode(Int.self, forKey: .pixelHeight)
        isEnabled = try container.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true
    }
}

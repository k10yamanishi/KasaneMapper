import Foundation

/// 隣のプロジェクターと重なる縁をなだらかに暗くする設定。幅は出力の幅 / 高さに対する比率。
public struct EdgeBlend: Codable, Sendable, Equatable {
    public var left: Double
    public var right: Double
    public var top: Double
    public var bottom: Double
    /// 明るさの補正 (プロジェクターのガンマ)。
    public var gamma: Double
    /// カーブの鋭さ。1 で直線、大きいほど S 字が強くなる。
    public var power: Double

    public init(left: Double = 0, right: Double = 0, top: Double = 0, bottom: Double = 0, gamma: Double = 2.2, power: Double = 2) {
        self.left = left
        self.right = right
        self.top = top
        self.bottom = bottom
        self.gamma = gamma
        self.power = power
    }

    public static let none = EdgeBlend()

    public var isActive: Bool {
        left > 0 || right > 0 || top > 0 || bottom > 0
    }
}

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
    /// エッジブレンド。
    public var edgeBlend: EdgeBlend
    /// 出力全体の明るさ (0...1)。本番のマスターフェーダー。0 で真っ黒。
    public var brightness: Double

    public init(
        id: UUID = UUID(),
        name: String,
        displayUUID: String? = nil,
        pixelWidth: Int,
        pixelHeight: Int,
        isEnabled: Bool = true,
        edgeBlend: EdgeBlend = .none,
        brightness: Double = 1
    ) {
        self.id = id
        self.name = name
        self.displayUUID = displayUUID
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.isEnabled = isEnabled
        self.edgeBlend = edgeBlend
        self.brightness = brightness
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, displayUUID, pixelWidth, pixelHeight, isEnabled, edgeBlend, brightness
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
        edgeBlend = try container.decodeIfPresent(EdgeBlend.self, forKey: .edgeBlend) ?? .none
        brightness = try container.decodeIfPresent(Double.self, forKey: .brightness) ?? 1
    }
}

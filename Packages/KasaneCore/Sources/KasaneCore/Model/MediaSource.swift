import Foundation

/// 入力素材。実際のテクスチャ供給はアプリ側の Source 実装が担い、ここでは定義だけを持つ。
public struct MediaSource: Codable, Identifiable, Sendable, Equatable {
    public var id: UUID
    public var name: String
    public var kind: SourceKind

    // 音声 (動画のみ有効)
    public var isMuted: Bool
    /// 0...1
    public var volume: Double
    /// CoreAudio のデバイス UID。nil ならシステムのデフォルト出力。
    public var audioOutputDeviceUID: String?
    /// シェーダー素材の入力の値 (入力の名前 → 値)。無い入力はシェーダーの既定値。
    public var shaderValues: [String: [Double]]
    /// シェーダー素材の画像の入力に選んだ素材 (入力の名前 → 素材の ID)。無い入力は何も映さない。
    public var shaderImageInputs: [String: UUID]
    /// シェーダー素材の音声の入力 (`audio` / `audioFFT`) に使う機器。CoreAudio のデバイス UID (AVCaptureDevice の uniqueID と同じ)。
    /// nil ならシステムの既定の入力。
    public var audioInputDeviceUID: String?
    /// 音声の入力の感度 (dB)。0 でそのまま。マイクの音が小さいときに上げる。
    public var audioInputGain: Double

    public init(
        id: UUID = UUID(),
        name: String,
        kind: SourceKind,
        isMuted: Bool = true,
        volume: Double = 1,
        audioOutputDeviceUID: String? = nil,
        shaderValues: [String: [Double]] = [:],
        shaderImageInputs: [String: UUID] = [:],
        audioInputDeviceUID: String? = nil,
        audioInputGain: Double = 0
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.isMuted = isMuted
        self.volume = volume
        self.audioOutputDeviceUID = audioOutputDeviceUID
        self.shaderValues = shaderValues
        self.shaderImageInputs = shaderImageInputs
        self.audioInputDeviceUID = audioInputDeviceUID
        self.audioInputGain = audioInputGain
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, kind, isMuted, volume, audioOutputDeviceUID, shaderValues, shaderImageInputs, audioInputDeviceUID, audioInputGain
    }

    /// 後から増えた項目は既定値で補い、古い書類も開けるようにする。
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        kind = try container.decode(SourceKind.self, forKey: .kind)
        isMuted = try container.decodeIfPresent(Bool.self, forKey: .isMuted) ?? true
        volume = try container.decodeIfPresent(Double.self, forKey: .volume) ?? 1
        audioOutputDeviceUID = try container.decodeIfPresent(String.self, forKey: .audioOutputDeviceUID)
        shaderValues = try container.decodeIfPresent([String: [Double]].self, forKey: .shaderValues) ?? [:]
        shaderImageInputs = try container.decodeIfPresent([String: UUID].self, forKey: .shaderImageInputs) ?? [:]
        audioInputDeviceUID = try container.decodeIfPresent(String.self, forKey: .audioInputDeviceUID)
        audioInputGain = try container.decodeIfPresent(Double.self, forKey: .audioInputGain) ?? 0
    }

    /// 音声設定を持つ種類か。
    public var hasAudio: Bool {
        if case .video = kind { return true }
        return false
    }
}

public enum SourceKind: Codable, Sendable, Equatable {
    /// 内蔵テストパターン (チェッカー + 方向マーカー)。
    case testPattern
    /// 静止画。パスはプロジェクトファイルからの相対パス。
    case image(path: String)
    /// 動画。パスはプロジェクトファイルからの相対パス。
    case video(path: String)
    /// Syphon サーバー。`appName` と `serverName` で識別。
    case syphon(appName: String, serverName: String)
    /// カメラ。AVCaptureDevice の uniqueID で識別。
    case camera(uniqueID: String, name: String)
    /// 内蔵の生成素材 (単色、グラデーション、ストライプなど)。素材ファイルが無くても映せる。
    case generator(GeneratorKind)
    /// ISF のシェーダー (.fs)。パスはプロジェクトファイルからの相対パス、アプリ同梱の例は `builtin:` で始まる。
    case shader(path: String)
}

/// 内蔵の生成素材の種類。描画はアプリ側のシェーダーが担う。
public enum GeneratorKind: String, Codable, Sendable, CaseIterable {
    case white, red, green, blue
    case gradient, stripes, noise, grid
    /// 黒。出力全体にかかるマスク面 (柱や窓を避ける) に使う。
    case black

    /// 時間で動く素材か。
    public var isAnimated: Bool {
        switch self {
        case .gradient, .stripes, .noise: return true
        case .white, .red, .green, .blue, .grid, .black: return false
        }
    }

    /// シェーダーに渡す番号。
    public var shaderIndex: Int32 {
        switch self {
        case .white: return 0
        case .red: return 1
        case .green: return 2
        case .blue: return 3
        case .gradient: return 4
        case .stripes: return 5
        case .noise: return 6
        case .grid: return 7
        case .black: return 8
        }
    }
}

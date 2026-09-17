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

    public init(
        id: UUID = UUID(),
        name: String,
        kind: SourceKind,
        isMuted: Bool = true,
        volume: Double = 1,
        audioOutputDeviceUID: String? = nil
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.isMuted = isMuted
        self.volume = volume
        self.audioOutputDeviceUID = audioOutputDeviceUID
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, kind, isMuted, volume, audioOutputDeviceUID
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
}

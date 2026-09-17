import Foundation

/// 入力素材。実際のテクスチャ供給はアプリ側の Source 実装が担い、ここでは定義だけを持つ。
public struct MediaSource: Codable, Identifiable, Sendable, Equatable {
    public var id: UUID
    public var name: String
    public var kind: SourceKind

    public init(id: UUID = UUID(), name: String, kind: SourceKind) {
        self.id = id
        self.name = name
        self.kind = kind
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
}

import Foundation

/// 保存単位。JSON にシリアライズする。
public struct MappingProject: Codable, Sendable, Equatable {
    public static let currentFormatVersion = 1

    public var formatVersion: Int
    public var name: String
    public var sources: [MediaSource]
    public var surfaces: [Surface]
    public var outputs: [OutputDisplay]
    /// 出力ペインの背景に敷く現場写真。無ければ nil (古い書類も nil)。
    public var referenceImage: ReferenceImage?

    public init(
        name: String,
        sources: [MediaSource] = [],
        surfaces: [Surface] = [],
        outputs: [OutputDisplay] = [],
        referenceImage: ReferenceImage? = nil
    ) {
        self.formatVersion = Self.currentFormatVersion
        self.name = name
        self.sources = sources
        self.surfaces = surfaces
        self.outputs = outputs
        self.referenceImage = referenceImage
    }
}

/// 出力ペインの背景に敷く写真 (プロジェクターの位置から撮ったもの)。出力には出ない。
public struct ReferenceImage: Codable, Sendable, Equatable {
    /// 書類からの相対パス。
    public var path: String
    public var opacity: Double
    public var isVisible: Bool

    public init(path: String, opacity: Double = 0.5, isVisible: Bool = true) {
        self.path = path
        self.opacity = opacity
        self.isVisible = isVisible
    }

    private enum CodingKeys: String, CodingKey {
        case path, opacity, isVisible
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        path = try container.decode(String.self, forKey: .path)
        opacity = try container.decodeIfPresent(Double.self, forKey: .opacity) ?? 0.5
        isVisible = try container.decodeIfPresent(Bool.self, forKey: .isVisible) ?? true
    }
}

extension MappingProject {
    public func encodedJSON() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }

    public static func decode(json: Data) throws -> MappingProject {
        try JSONDecoder().decode(MappingProject.self, from: json)
    }
}

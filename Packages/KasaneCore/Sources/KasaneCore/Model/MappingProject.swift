import Foundation

/// 保存単位。JSON にシリアライズする。
public struct MappingProject: Codable, Sendable, Equatable {
    public static let currentFormatVersion = 1

    public var formatVersion: Int
    public var name: String
    public var sources: [MediaSource]
    public var surfaces: [Surface]
    public var outputs: [OutputDisplay]

    public init(
        name: String,
        sources: [MediaSource] = [],
        surfaces: [Surface] = [],
        outputs: [OutputDisplay] = []
    ) {
        self.formatVersion = Self.currentFormatVersion
        self.name = name
        self.sources = sources
        self.surfaces = surfaces
        self.outputs = outputs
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

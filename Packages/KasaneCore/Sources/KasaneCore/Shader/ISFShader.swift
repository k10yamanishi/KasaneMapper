import Foundation

/// ISF (Interactive Shader Format) の 1 ファイル。先頭の `/*{ ... }*/` に JSON の説明があり、その後ろが GLSL のフラグメントシェーダー。
///
/// 対応するのは「画像を入力に取らない 1 パスの生成シェーダー」(ISF の GENERATOR)。数値 / 真偽 / 整数 / 色 / 座標の入力はインスペクタで変えられる。
/// 画像入力、複数パス、音声入力は未対応 (読み込み時にエラーにする)。
public struct ISFShader: Sendable, Equatable {
    public struct Input: Sendable, Equatable {
        public enum Kind: String, Sendable, Equatable {
            case float, bool, long, color, point2D, event
        }

        public var name: String
        public var label: String
        public var kind: Kind
        /// 既定値。float / bool / long / event は 1 個、color は 4 個 (RGBA)、point2D は 2 個。
        public var defaultValue: [Double]
        public var minimum: [Double]?
        public var maximum: [Double]?
        /// long の選択肢 (値とラベル)。
        public var choices: [(value: Int, label: String)]

        /// シェーダーに渡す値の個数。
        public var componentCount: Int {
            switch kind {
            case .color: return 4
            case .point2D: return 2
            case .float, .bool, .long, .event: return 1
            }
        }

        public static func == (lhs: Input, rhs: Input) -> Bool {
            lhs.name == rhs.name && lhs.label == rhs.label && lhs.kind == rhs.kind && lhs.defaultValue == rhs.defaultValue
                && lhs.minimum == rhs.minimum && lhs.maximum == rhs.maximum
                && lhs.choices.map(\.value) == rhs.choices.map(\.value) && lhs.choices.map(\.label) == rhs.choices.map(\.label)
        }
    }

    public enum ParseError: Error, Equatable, LocalizedError {
        case missingHeader
        case invalidHeader(String)
        case unsupportedInput(name: String, type: String)
        case multiplePasses
        case usesImages

        public var errorDescription: String? {
            switch self {
            case .missingHeader:
                return "The file does not start with an ISF header (/*{ ... }*/)."
            case .invalidHeader(let reason):
                return "The ISF header could not be read: \(reason)"
            case .unsupportedInput(let name, let type):
                return "The input \"\(name)\" uses the type \"\(type)\", which is not supported yet. Only generators (no image or audio inputs) can be loaded."
            case .multiplePasses:
                return "Shaders with multiple passes are not supported yet."
            case .usesImages:
                return "Shaders that read images are not supported yet. Only generators can be loaded."
            }
        }
    }

    public var description: String
    public var credit: String
    public var inputs: [Input]
    /// ヘッダーを除いた GLSL。
    public var body: String

    public init(source: String) throws {
        guard let open = source.range(of: "/*"), source[source.startIndex..<open.lowerBound].allSatisfy(\.isWhitespace),
              let close = source.range(of: "*/", range: open.upperBound..<source.endIndex)
        else { throw ParseError.missingHeader }
        let json = source[open.upperBound..<close.lowerBound]
        body = String(source[close.upperBound...])

        let object: Any
        do {
            object = try JSONSerialization.jsonObject(with: Data(json.utf8))
        } catch {
            throw ParseError.invalidHeader(error.localizedDescription)
        }
        guard let header = object as? [String: Any] else { throw ParseError.invalidHeader("not an object") }
        description = header["DESCRIPTION"] as? String ?? ""
        credit = header["CREDIT"] as? String ?? ""
        if let passes = header["PASSES"] as? [Any], passes.count > 1 {
            throw ParseError.multiplePasses
        }
        if (header["IMPORTED"] as? [String: Any])?.isEmpty == false {
            throw ParseError.usesImages
        }

        inputs = []
        for case let item as [String: Any] in header["INPUTS"] as? [Any] ?? [] {
            guard let name = item["NAME"] as? String, let type = item["TYPE"] as? String else { continue }
            guard let kind = Input.Kind(rawValue: type) else {
                throw ParseError.unsupportedInput(name: name, type: type)
            }
            let fallback: [Double] = kind == .color ? [1, 1, 1, 1] : kind == .point2D ? [0, 0] : [0]
            var input = Input(
                name: name,
                label: item["LABEL"] as? String ?? name,
                kind: kind,
                defaultValue: Self.numbers(item["DEFAULT"]) ?? fallback,
                minimum: Self.numbers(item["MIN"]),
                maximum: Self.numbers(item["MAX"]),
                choices: []
            )
            if input.defaultValue.count < input.componentCount {
                input.defaultValue += fallback.dropFirst(input.defaultValue.count)
            }
            if kind == .long, let values = Self.numbers(item["VALUES"]) {
                let labels = item["LABELS"] as? [String] ?? values.map { String(Int($0)) }
                input.choices = zip(values, labels).map { (Int($0), $1) }
            }
            inputs.append(input)
        }

        let code = Self.strippingComments(body)
        if code.contains("IMG_") || code.contains("texture2D") || code.contains("texture(") {
            throw ParseError.usesImages
        }
    }

    /// 数値、真偽、数値の配列を Double の配列にする。
    private static func numbers(_ value: Any?) -> [Double]? {
        switch value {
        case let number as Double: return [number]
        case let number as Int: return [Double(number)]
        case let flag as Bool: return [flag ? 1 : 0]
        case let list as [Any]: return list.flatMap { numbers($0) ?? [] }
        default: return nil
        }
    }

    /// 入力の値を並べた配列 (シェーダーに渡す順)。`values` に無い入力は既定値。
    public func packedValues(_ values: [String: [Double]]) -> [Float] {
        inputs.flatMap { input -> [Float] in
            let value = values[input.name].flatMap { $0.count == input.componentCount ? $0 : nil } ?? input.defaultValue
            return value.prefix(input.componentCount).map(Float.init)
        }
    }

    /// `//` と `/* */` のコメントを取り除く (画像入力の検出用)。
    static func strippingComments(_ code: String) -> String {
        var result = ""
        var index = code.startIndex
        while index < code.endIndex {
            let rest = code[index...]
            if rest.hasPrefix("//") {
                index = rest.firstIndex(of: "\n") ?? code.endIndex
            } else if rest.hasPrefix("/*") {
                index = rest.range(of: "*/").map(\.upperBound) ?? code.endIndex
            } else {
                result.append(code[index])
                index = code.index(after: index)
            }
        }
        return result
    }
}

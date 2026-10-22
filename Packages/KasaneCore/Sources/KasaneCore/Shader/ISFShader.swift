import Foundation

/// ISF (Interactive Shader Format) の 1 ファイル。先頭の `/*{ ... }*/` に JSON の説明があり、その後ろが GLSL のフラグメントシェーダー。
///
/// 生成シェーダー (GENERATOR) と、画像を入力に取るエフェクト (FILTER) を読める。数値 / 真偽 / 整数 / 色 / 座標の入力はインスペクタで変えられ、
/// 画像の入力にはライブラリの素材を選ぶ。`PASSES` による複数パス (`PERSISTENT` で前のフレームを残すバッファも) に対応する。
/// 音声の入力 (`audio` / `audioFFT`) はアプリが音声の入力機器から画像にして渡し、`IMPORTED` の画像はアプリが .fs の横から読む。
/// 同じ名前の `.vs` (頂点シェーダー) があれば `vertexBody` に入れる。
public struct ISFShader: Sendable, Equatable {
    public struct Input: Sendable, Equatable {
        public enum Kind: String, Sendable, Equatable {
            case float, bool, long, color, point2D, event
            /// 画像。値は持たず、アプリ側で素材のテクスチャを渡す。
            case image
            /// 音声の波形 (`audio`) と、周波数ごとの強さ (`audioFFT`)。値は持たず、アプリが音声の入力を画像にして渡す
            /// (横がサンプル / 周波数、縦がチャンネル)。`MAX` は横の個数 (`ISFAudio.width(of:)`)。
            case audio, audioFFT

            /// テクスチャとして渡す入力か (画像と音声)。
            public var isTexture: Bool {
                switch self {
                case .image, .audio, .audioFFT: return true
                case .float, .bool, .long, .color, .point2D, .event: return false
                }
            }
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
        /// float の刻み (`STEP`。ISF の仕様には無い、このアプリの拡張)。1 ならスライダーが整数で止まる。nil なら連続。
        public var step: Double? = nil

        /// シェーダーに渡す値の個数。画像と音声は値を持たないので 0。
        public var componentCount: Int {
            switch kind {
            case .color: return 4
            case .point2D: return 2
            case .float, .bool, .long, .event: return 1
            case .image, .audio, .audioFFT: return 0
            }
        }

        public static func == (lhs: Input, rhs: Input) -> Bool {
            lhs.name == rhs.name && lhs.label == rhs.label && lhs.kind == rhs.kind && lhs.defaultValue == rhs.defaultValue
                && lhs.minimum == rhs.minimum && lhs.maximum == rhs.maximum && lhs.step == rhs.step
                && lhs.choices.map(\.value) == rhs.choices.map(\.value) && lhs.choices.map(\.label) == rhs.choices.map(\.label)
        }
    }

    /// `PASSES` の 1 つ分。`target` の無いパスは最終の出力に描く。
    public struct Pass: Sendable, Equatable {
        /// 描き先のバッファの名前。後のパス (と、次のフレーム) から画像として読める。
        public var target: String?
        /// 前のフレームの内容を残すか。
        public var isPersistent: Bool
        /// 浮動小数のバッファにするか (`FLOAT`)。
        public var isFloat: Bool
        /// 大きさの式 (`$WIDTH / 2.0` など)。nil なら出力と同じ。
        public var width: String?
        public var height: String?

        public init(target: String? = nil, isPersistent: Bool = false, isFloat: Bool = false, width: String? = nil, height: String? = nil) {
            self.target = target
            self.isPersistent = isPersistent
            self.isFloat = isFloat
            self.width = width
            self.height = height
        }
    }

    /// `IMPORTED` の画像 1 枚。シェーダーからは画像の入力と同じく `IMG_NORM_PIXEL(name, ...)` などで読む。
    public struct ImportedImage: Sendable, Equatable {
        public var name: String
        /// .fs のあるフォルダからの相対パス。
        public var path: String

        public init(name: String, path: String) {
            self.name = name
            self.path = path
        }
    }

    public enum ParseError: Error, Equatable, LocalizedError {
        case missingHeader
        case invalidHeader(String)
        case unsupportedInput(name: String, type: String)
        /// キューブマップ (`"TYPE": "cube"`) や、`PATH` の無い `IMPORTED`。
        case unsupportedImport(name: String)

        public var errorDescription: String? {
            switch self {
            case .missingHeader:
                return "The file does not start with an ISF header (/*{ ... }*/)."
            case .invalidHeader(let reason):
                return "The ISF header could not be read: \(reason)"
            case .unsupportedInput(let name, let type):
                return "The input \"\(name)\" uses the type \"\(type)\", which is not supported."
            case .unsupportedImport(let name):
                return "The imported image \"\(name)\" cannot be used. Only 2D image files are supported (not cube maps)."
            }
        }
    }

    public var description: String
    public var credit: String
    /// `CATEGORIES` ("Generator"、"Stylize" など)。メニューの分類に使う。
    public var categories: [String]
    public var inputs: [Input]
    /// `PASSES` の並び。書いていなければ空 (出力に 1 回描く)。
    public var passes: [Pass]
    /// `IMPORTED` の画像 (名前の順)。
    public var importedImages: [ImportedImage]
    /// ヘッダーを除いた GLSL。
    public var body: String
    /// 頂点シェーダー (.fs と同じ名前の .vs) の GLSL。無ければ全面の四角形を描く既定の頂点シェーダー。
    public var vertexBody: String?

    /// 画像の入力があるか (ISF の FILTER)。
    public var isEffect: Bool { inputs.contains { $0.kind == .image } }

    /// 音声の入力 (`audio` / `audioFFT`) があるか。
    public var usesAudio: Bool { inputs.contains { $0.kind == .audio || $0.kind == .audioFFT } }

    /// 同梱のプリセットをメニューで分けるときの分類。
    public enum PresetGroup: Sendable, CaseIterable {
        /// 映像を作るもの
        case generator
        /// 位置やピント、色を合わせるための図 (`CATEGORIES` に "Test Pattern")
        case testPattern
        /// 別の素材を加工するもの (画像の入力がある)
        case effect
    }

    public var presetGroup: PresetGroup {
        if isEffect { return .effect }
        return categories.contains("Test Pattern") ? .testPattern : .generator
    }

    /// パスの描き先の名前 (重複なし、`PASSES` の順)。
    public var targetNames: [String] {
        var names: [String] = []
        for case let name? in passes.map(\.target) where !names.contains(name) {
            names.append(name)
        }
        return names
    }

    /// シェーダーが読む画像の名前。画像と音声の入力 (`INPUTS` の順)、`IMPORTED` の画像、パスの描き先の順に並ぶ。
    /// Metal のテクスチャの番号はこの順。
    public var imageNames: [String] {
        inputs.filter(\.kind.isTexture).map(\.name) + importedImages.map(\.name) + targetNames
    }

    /// - Parameter vertexSource: 同じ名前の .vs の中身。無ければ nil。
    public init(source: String, vertexSource: String? = nil) throws {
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
        categories = header["CATEGORIES"] as? [String] ?? []
        importedImages = try Self.importedImages(in: header["IMPORTED"])
        passes = Self.passes(in: header)
        vertexBody = vertexSource

        inputs = []
        for case let item as [String: Any] in header["INPUTS"] as? [Any] ?? [] {
            guard let name = item["NAME"] as? String, let type = item["TYPE"] as? String else { continue }
            guard let kind = Input.Kind(rawValue: type) else {
                throw ParseError.unsupportedInput(name: name, type: type)
            }
            let fallback: [Double] = kind == .color ? [1, 1, 1, 1] : kind == .point2D ? [0, 0] : kind.isTexture ? [] : [0]
            var input = Input(
                name: name,
                label: item["LABEL"] as? String ?? name,
                kind: kind,
                defaultValue: Self.numbers(item["DEFAULT"]) ?? fallback,
                minimum: Self.numbers(item["MIN"]),
                maximum: Self.numbers(item["MAX"]),
                choices: []
            )
            if let step = Self.numbers(item["STEP"])?.first, step > 0 {
                input.step = step
            }
            if input.defaultValue.count < input.componentCount {
                input.defaultValue += fallback.dropFirst(input.defaultValue.count)
            }
            if kind == .long, let values = Self.numbers(item["VALUES"]) {
                let labels = item["LABELS"] as? [String] ?? values.map { String(Int($0)) }
                input.choices = zip(values, labels).map { (Int($0), $1) }
            }
            inputs.append(input)
        }
    }

    /// `IMPORTED` を読む。ISF 2 は名前 → `{ "PATH": ... }` の辞書、ISF 1 は `{ "NAME": ..., "PATH": ... }` の配列。
    private static func importedImages(in value: Any?) throws -> [ImportedImage] {
        var items: [(name: String, item: [String: Any])] = []
        if let dictionary = value as? [String: Any] {
            items = dictionary.compactMap { name, item in (item as? [String: Any]).map { (name, $0) } }
        } else if let list = value as? [Any] {
            items = list.compactMap { item in
                guard let item = item as? [String: Any], let name = item["NAME"] as? String else { return nil }
                return (name, item)
            }
        }
        return try items.sorted { $0.name < $1.name }.map { name, item in
            guard (item["TYPE"] as? String)?.lowercased() != "cube", let path = item["PATH"] as? String, !path.isEmpty else {
                throw ParseError.unsupportedImport(name: name)
            }
            return ImportedImage(name: name, path: path)
        }
    }

    /// `PASSES` を読む。ISF 1 の `PERSISTENT_BUFFERS` (名前の配列か、名前 → 大きさの辞書) に書いたバッファも前のフレームを残す。
    private static func passes(in header: [String: Any]) -> [Pass] {
        var persistentNames: Set<String> = []
        var persistentSizes: [String: [String: Any]] = [:]
        if let names = header["PERSISTENT_BUFFERS"] as? [String] {
            persistentNames = Set(names)
        } else if let buffers = header["PERSISTENT_BUFFERS"] as? [String: Any] {
            persistentNames = Set(buffers.keys)
            persistentSizes = buffers.compactMapValues { $0 as? [String: Any] }
        }
        return (header["PASSES"] as? [Any] ?? []).map { item in
            let item = item as? [String: Any] ?? [:]
            let target = (item["TARGET"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            let legacy = target.flatMap { persistentSizes[$0] } ?? [:]
            return Pass(
                target: target,
                isPersistent: flag(item["PERSISTENT"]) || target.map(persistentNames.contains) == true,
                isFloat: flag(item["FLOAT"]) || flag(legacy["FLOAT"]),
                width: expression(item["WIDTH"] ?? legacy["WIDTH"]),
                height: expression(item["HEIGHT"] ?? legacy["HEIGHT"])
            )
        }
    }

    /// 真偽、数値、文字列 ("true" / "1") のどれで書かれていても読む。
    private static func flag(_ value: Any?) -> Bool {
        switch value {
        case let flag as Bool: return flag
        case let number as Double: return number != 0
        case let number as Int: return number != 0
        case let text as String: return ["true", "1", "yes"].contains(text.lowercased())
        default: return false
        }
    }

    /// 大きさの式。数値で書かれていれば文字列にする。
    private static func expression(_ value: Any?) -> String? {
        switch value {
        case let text as String: return text.trimmingCharacters(in: .whitespaces).isEmpty ? nil : text
        case let number as Double: return String(number)
        case let number as Int: return String(number)
        default: return nil
        }
    }

    /// パスの描き先の大きさ (ピクセル)。式は `$WIDTH` / `$HEIGHT` (出力の大きさ) と数値の入力 (`$名前`) を使える。
    /// 読めない式は出力と同じ大きさにする。
    public func size(of pass: Pass, renderWidth: Int, renderHeight: Int, values: [String: [Double]] = [:]) -> (width: Int, height: Int) {
        var variables: [String: Double] = ["WIDTH": Double(renderWidth), "HEIGHT": Double(renderHeight)]
        for input in inputs where input.componentCount == 1 {
            let value = values[input.name].flatMap { $0.count == 1 ? $0 : nil } ?? input.defaultValue
            variables[input.name] = value.first ?? 0
        }
        func evaluate(_ expression: String?, fallback: Int) -> Int {
            guard let expression, let value = ISFExpression.evaluate(expression, variables: variables), value.isFinite else { return fallback }
            return min(max(Int(value), 1), 16384)
        }
        return (evaluate(pass.width, fallback: renderWidth), evaluate(pass.height, fallback: renderHeight))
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
}

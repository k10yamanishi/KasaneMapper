import AppKit
import KasaneCore

/// アプリ同梱のプリセット映像 (Resources/Shaders/*.fs) の 1 本。
struct ShaderPreset: Identifiable {
    /// ファイル名 (`fire.fs`)。素材 > プリセット映像 のメニューの representedObject と同じ。
    let file: String
    /// 表示名 (日本語では訳した名前)。
    let title: String
    /// 説明 (日本語では訳した説明)。
    let description: String
    let group: ISFShader.PresetGroup

    var id: String { file }

    @MainActor var url: URL? { ShaderSource.builtinFolder?.appendingPathComponent(file) }

    /// 見本の絵 (Resources/Shaders/Thumbnails/<名前>.jpg、scripts/render-preset-thumbnails.sh で描く)。
    @MainActor var thumbnail: NSImage? {
        ShaderPresets.thumbnail(for: self)
    }
}

/// 同梱のプリセットの一覧。メニューとプリセット映像のウィンドウで使う。
@MainActor
enum ShaderPresets {
    /// 分類ごとに、名前の順に並べたもの。最初に使うときに 1 回だけファイルを読む。
    static let all: [ShaderPreset] = {
        let files = ShaderSource.builtinFolder.flatMap { try? FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil) } ?? []
        let presets = files.filter { KasaneDocument.isShader($0) }.compactMap { url -> ShaderPreset? in
            guard let source = try? String(contentsOf: url, encoding: .utf8), let shader = try? ISFShader(source: source) else { return nil }
            return ShaderPreset(
                file: url.lastPathComponent,
                title: ShaderSource.title(for: url),
                description: ShaderSource.localized(shader.description),
                group: shader.presetGroup
            )
        }
        return presets.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }()

    static func presets(in group: ISFShader.PresetGroup) -> [ShaderPreset] {
        all.filter { $0.group == group }
    }

    static func title(of group: ISFShader.PresetGroup) -> String {
        switch group {
        case .generator: return L("Generators")
        case .testPattern: return L("Test Patterns")
        case .effect: return L("Effects")
        }
    }

    private static var thumbnails: [String: NSImage] = [:]

    static func thumbnail(for preset: ShaderPreset) -> NSImage? {
        if let cached = thumbnails[preset.file] { return cached }
        let name = (preset.file as NSString).deletingPathExtension
        guard let url = ShaderSource.builtinFolder?.appendingPathComponent("Thumbnails/\(name).jpg"),
              let image = NSImage(contentsOf: url)
        else { return nil }
        // 320×180 ピクセルの絵を 160×90 ポイント (Retina でちょうど) として扱う
        image.size = NSSize(width: 160, height: 90)
        thumbnails[preset.file] = image
        return image
    }

    /// メニューに付ける小さな見本。
    static func menuThumbnail(for preset: ShaderPreset) -> NSImage? {
        guard let image = thumbnail(for: preset) else { return nil }
        let size = NSSize(width: 48, height: 27)
        return NSImage(size: size, flipped: false) { rect in
            NSBezierPath(roundedRect: rect, xRadius: 3, yRadius: 3).addClip()
            image.draw(in: rect)
            return true
        }
    }
}

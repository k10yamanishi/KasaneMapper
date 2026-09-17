import Foundation
import KasaneCore
import Syphon

/// 編集状態 (`MappingState` + `OutputManager`) と保存形式 (`MappingProject`) の相互変換。
///
/// いまはサーフェス 1 枚だけを扱う。複数サーフェスは Phase 1 後半で対応する。
@MainActor
enum ProjectSnapshot {
    static func makeProject(
        name: String,
        state: MappingState,
        outputs: OutputManager,
        relativeTo base: URL?
    ) -> MappingProject {
        let source = mediaSource(for: state.source, relativeTo: base)
        let outputDisplays = outputs.savedOutputs
        let surface = Surface(
            name: "Surface 1",
            sourceID: source.id,
            outputID: outputDisplays.first?.id,
            shape: .quad(state.quad),
            isFlippedVertically: state.flipVertically
        )
        return MappingProject(name: name, sources: [source], surfaces: [surface], outputs: outputDisplays)
    }

    /// プロジェクトを編集状態へ適用する。出力ウィンドウは呼び出し側が `OutputManager.restore` で復元する。
    /// - Returns: 適用できなかった項目の説明。
    static func apply(
        _ project: MappingProject,
        to state: MappingState,
        relativeTo base: URL?,
        services: AppServices
    ) -> [String] {
        var warnings: [String] = []

        guard let surface = project.surfaces.first else {
            state.load(quad: MappingState.defaultQuad, flipVertically: false)
            state.source = services.testPatternSource
            return warnings
        }

        var quad = MappingState.defaultQuad
        if case .quad(let saved) = surface.shape {
            quad = saved
        }
        state.load(quad: quad, flipVertically: surface.isFlippedVertically)

        let media = project.sources.first { $0.id == surface.sourceID } ?? project.sources.first
        state.source = makeSource(media, relativeTo: base, services: services, warnings: &warnings)

        if project.surfaces.count > 1 {
            warnings.append("複数サーフェスはまだ未対応のため、最初の 1 枚だけを読み込みました。")
        }
        return warnings
    }

    // MARK: - Sources

    static func mediaSource(for source: any TextureSource, relativeTo base: URL?) -> MediaSource {
        if let video = source as? VideoSource {
            let path = base.map { RelativePath.make(from: video.url, relativeTo: $0) } ?? video.url.path
            return MediaSource(name: video.displayName, kind: .video(path: path))
        }
        if let syphon = source as? SyphonSource {
            let appName = syphon.serverDescription[SyphonServerDescriptionAppNameKey] as? String ?? ""
            let serverName = syphon.serverDescription[SyphonServerDescriptionNameKey] as? String ?? ""
            return MediaSource(name: syphon.displayName, kind: .syphon(appName: appName, serverName: serverName))
        }
        return MediaSource(name: "Test Pattern", kind: .testPattern)
    }

    private static func makeSource(
        _ media: MediaSource?,
        relativeTo base: URL?,
        services: AppServices,
        warnings: inout [String]
    ) -> any TextureSource {
        guard let media else { return services.testPatternSource }

        switch media.kind {
        case .testPattern:
            return services.testPatternSource

        case .image(let path):
            warnings.append("静止画はまだ未対応です: \(path)")
            return services.testPatternSource

        case .video(let path):
            let url = RelativePath.resolve(path, relativeTo: base)
            do {
                return try VideoSource(url: url, device: services.device)
            } catch {
                warnings.append(error.localizedDescription)
                return services.testPatternSource
            }

        case .syphon(let appName, let serverName):
            let matches = SyphonServerDirectory.shared().servers(
                matchingName: serverName.isEmpty ? nil : serverName,
                appName: appName.isEmpty ? nil : appName
            )
            if let description = matches.first {
                let dictionary: [String: Any] = description
                if let source = SyphonSource(serverDescription: dictionary, device: services.device) {
                    return source
                }
            }
            warnings.append("Syphon サーバーが見つかりません: \(appName) – \(serverName)。テストパターンに置き換えました。")
            return services.testPatternSource
        }
    }
}

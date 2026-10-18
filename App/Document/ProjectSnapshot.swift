import AVFoundation
import Foundation
import KasaneCore
import Syphon

/// 編集状態 (`MappingState` + `OutputManager`) と保存形式 (`MappingProject`) の相互変換。
@MainActor
enum ProjectSnapshot {
    static func makeProject(
        name: String,
        state: MappingState,
        outputs: OutputManager,
        relativeTo base: URL?
    ) -> MappingProject {
        let sources = state.sources.map { media -> MediaSource in
            var saved = media
            // ファイル素材は実行時に絶対パスで持っているので、保存時に書類からの相対パスへ直す
            if let file = state.runtimeSource(for: media.id) as? FileBackedSource {
                let path = base.map { RelativePath.make(from: file.url, relativeTo: $0) } ?? file.url.path
                switch media.kind {
                case .video: saved.kind = .video(path: path)
                case .image: saved.kind = .image(path: path)
                case .shader: saved.kind = .shader(path: builtinShaderPath(for: file.url) ?? path)
                default: break
                }
            }
            return saved
        }

        let outputDisplays = outputs.outputsForSaving(referencedBy: state.surfaces)
        let outputIDs = Set(outputDisplays.map(\.id))
        let surfaces = state.surfaces.enumerated().map { index, surface -> Surface in
            var saved = surface
            saved.zIndex = index
            // 存在しない出力への割り当ては「全出力」に戻す
            if let id = saved.outputID, !outputIDs.contains(id) {
                saved.outputID = nil
            }
            return saved
        }

        let referenceImage = state.reference.map { reference -> ReferenceImage in
            let path = base.map { RelativePath.make(from: reference.url, relativeTo: $0) } ?? reference.url.path
            return ReferenceImage(path: path, opacity: reference.opacity, isVisible: reference.isVisible)
        }
        return MappingProject(name: name, sources: sources, surfaces: surfaces, outputs: outputDisplays, referenceImage: referenceImage, scenes: state.scenes)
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
        var sources: [MediaSource] = []
        var runtimes: [UUID: any TextureSource] = [:]

        for media in project.sources {
            sources.append(media)
            if let runtime = makeRuntime(for: media, relativeTo: base, services: services, warnings: &warnings) {
                runtimes[media.id] = runtime
            }
        }

        // テストパターンは常に使えるようにしておく
        let hasTestPattern = sources.contains {
            if case .testPattern = $0.kind { return true }
            return false
        }
        if !hasTestPattern {
            let media = MediaSource(name: "Test Pattern", kind: .testPattern)
            sources.append(media)
            runtimes[media.id] = services.testPatternSource
        }

        var surfaces = project.surfaces.sorted { $0.zIndex < $1.zIndex }
        if surfaces.isEmpty {
            surfaces = [Surface(name: "Surface 1", sourceID: sources.first?.id, shape: .quad(MappingState.defaultQuad))]
        }

        state.load(surfaces: surfaces, sources: sources, runtimes: runtimes)
        state.setScenes(project.scenes)

        if let reference = project.referenceImage {
            let url = RelativePath.resolve(reference.path, relativeTo: base)
            do {
                try state.setReference(url: url, opacity: reference.opacity, isVisible: reference.isVisible)
            } catch {
                warnings.append(error.localizedDescription)
            }
        }
        return warnings
    }

    // MARK: - Runtime sources

    private static func makeRuntime(
        for media: MediaSource,
        relativeTo base: URL?,
        services: AppServices,
        warnings: inout [String]
    ) -> (any TextureSource)? {
        switch media.kind {
        case .testPattern:
            return services.testPatternSource

        case .image(let path):
            let url = RelativePath.resolve(path, relativeTo: base)
            do {
                return try ImageSource(url: url, device: services.device)
            } catch {
                warnings.append(error.localizedDescription)
                return nil
            }

        case .video(let path):
            let url = RelativePath.resolve(path, relativeTo: base)
            do {
                if HapVideoSource.isHap(url: url) {
                    return try HapVideoSource(url: url, device: services.device)
                }
                return try VideoSource(url: url, device: services.device)
            } catch {
                warnings.append(error.localizedDescription)
                return nil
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
            warnings.append(String(localized: "Syphon server not found: \(appName + " – " + serverName)"))
            return nil

        case .generator(let kind):
            do {
                return try GeneratorSource(kind: kind, renderer: services.generatorRenderer)
            } catch {
                warnings.append(error.localizedDescription)
                return nil
            }

        case .shader(let path):
            let url = resolveShader(path, relativeTo: base)
            do {
                return try ShaderSource(url: url, device: services.device, commandQueue: services.renderer.commandQueue)
            } catch {
                warnings.append(error.localizedDescription)
                return nil
            }

        case .camera(let uniqueID, let name):
            guard AVCaptureDevice.authorizationStatus(for: .video) == .authorized,
                  let device = CameraSource.availableDevices.first(where: { $0.uniqueID == uniqueID })
            else {
                warnings.append(String(localized: "Camera not found: \(name)"))
                return nil
            }
            do {
                return try CameraSource(device: device, metalDevice: services.device)
            } catch {
                warnings.append(error.localizedDescription)
                return nil
            }
        }
    }

    // MARK: - Shaders

    private static let builtinPrefix = "builtin:"

    /// アプリ同梱の例なら `builtin:plasma.fs` の形にする (アプリの場所が変わっても開けるように)。
    private static func builtinShaderPath(for url: URL) -> String? {
        guard let folder = ShaderSource.builtinFolder?.standardizedFileURL,
              url.standardizedFileURL.deletingLastPathComponent() == folder
        else { return nil }
        return builtinPrefix + url.lastPathComponent
    }

    private static func resolveShader(_ path: String, relativeTo base: URL?) -> URL {
        if path.hasPrefix(builtinPrefix), let folder = ShaderSource.builtinFolder {
            return folder.appendingPathComponent(String(path.dropFirst(builtinPrefix.count)))
        }
        return RelativePath.resolve(path, relativeTo: base)
    }

    // MARK: - Media descriptions

    static func media(for shader: ShaderSource) -> MediaSource {
        MediaSource(name: shader.displayName, kind: .shader(path: shader.url.path))
    }

    static func media(for generator: GeneratorSource) -> MediaSource {
        MediaSource(name: generator.displayName, kind: .generator(generator.kind))
    }

    static func media(for video: VideoSource) -> MediaSource {
        MediaSource(name: video.displayName, kind: .video(path: video.url.path))
    }

    static func media(for image: ImageSource) -> MediaSource {
        MediaSource(name: image.displayName, kind: .image(path: image.url.path))
    }

    static func media(for syphon: SyphonSource) -> MediaSource {
        let appName = syphon.serverDescription[SyphonServerDescriptionAppNameKey] as? String ?? ""
        let serverName = syphon.serverDescription[SyphonServerDescriptionNameKey] as? String ?? ""
        return MediaSource(name: syphon.displayName, kind: .syphon(appName: appName, serverName: serverName))
    }
}

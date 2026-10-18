import AppKit
import KasaneCore

/// OSC / MIDI / Web リモコンから来た操作を、最前面の書類に適用する。
/// 住所は「インスペクタの項目名がそのまま住所」になるようにしてある (TouchOSC などから推測で叩けるように)。
@MainActor
enum RemoteCommands {
    static var document: KasaneDocument? {
        (NSDocumentController.shared.currentDocument as? KasaneDocument)
            ?? NSDocumentController.shared.documents.compactMap { $0 as? KasaneDocument }.first
    }

    /// OSC の住所と引数で実行する。対応する住所は docs/USAGE.md を参照。
    static func handle(address: String, arguments: [OSCArgument]) {
        guard let document else { return }
        let state = document.state
        let outputs = document.outputManager
        let parts = address.split(separator: "/").map { String($0).removingPercentEncoding ?? String($0) }
        guard let head = parts.first else { return }
        let values = arguments.compactMap(\.doubleValue)
        let value = values.first

        func flag(_ current: Bool) -> Bool {
            value.map { $0 > 0.5 } ?? !current
        }
        /// ボタンを離したとき (値 0) には動かない操作。MIDI の CC や TouchOSC のボタンは押すと 1、離すと 0 を送るので。
        var isRelease: Bool {
            value.map { $0 <= 0 } ?? false
        }

        switch head {
        case "scene":
            let number = parts.count > 1 ? Int(parts[1]) : value.map { Int($0) }
            if parts.count > 1, isRelease { return }
            guard let number, state.scenes.indices.contains(number - 1) else { return }
            state.applyScene(id: state.scenes[number - 1].id)
        case "blackout":
            state.isBlackedOut = flag(state.isBlackedOut)
        case "pattern":
            state.showsAlignmentPattern = flag(state.showsAlignmentPattern)
        case "controls":
            state.showsControlsInOutput = flag(state.showsControlsInOutput)
        case "play":
            if !isRelease, state.isPlaybackPaused { state.togglePlayback() }
        case "pause":
            if !isRelease, state.isLive, !state.isPlaybackPaused { state.togglePlayback() }
        case "playpause":
            if !isRelease { state.togglePlayback() }
        case "brightness":
            // 値が無ければ 0 と 1 を切り替える (ボタンに割り当てたとき)
            let current = outputs.savedOutputs.map(\.brightness).min() ?? 1
            let target = value ?? (current > 0.5 ? 0 : 1)
            for output in outputs.savedOutputs {
                outputs.updateOutput(id: output.id) { $0.brightness = min(max(target, 0), 1) }
            }
        case "output":
            guard parts.count >= 3, let output = outputs.savedOutputs.first(where: { $0.name == parts[1] }) else { return }
            if parts[2] == "brightness" {
                let target = value ?? (output.brightness > 0.5 ? 0 : 1)
                outputs.updateOutput(id: output.id) { $0.brightness = min(max(target, 0), 1) }
            }
        case "surface":
            guard parts.count >= 3, let surface = state.surfaces.first(where: { $0.name == parts[1] }) else { return }
            handleSurface(surface, command: parts[2], values: values, in: document)
        default:
            break
        }
    }

    /// `/surface/<名前>/<操作>`。
    private static func handleSurface(_ original: Surface, command: String, values: [Double], in document: KasaneDocument) {
        let state = document.state
        var surface = original
        let value = values.first
        switch command {
        case "opacity":
            surface.opacity = min(max(value ?? (surface.opacity > 0.5 ? 0 : 1), 0), 1)
        case "visible":
            surface.isVisible = value.map { $0 > 0.5 } ?? !surface.isVisible
        case "select":
            // 選んで、角 (0 左上、1 右上、2 右下、3 左下) が指定されていればそこをフォーカスする。出力にコントロールを表示していれば壁でも分かる
            state.select(surface.id)
            state.focusedHandleIndex = value.flatMap { Int(exactly: $0.rounded()) }.flatMap { SurfaceOutline.cornerHandleIndex(of: surface.shape, corner: $0) }
            return
        case "nudge":
            // 引数: 角 (-1 で面全体)、横、縦 (出力ピクセル、右と下が正)
            guard values.count >= 3, !surface.isLocked else { return }
            let size = pixelSize(for: surface, in: document)
            let delta = SIMD2(values[1] / size.width * 2, -values[2] / size.height * 2)
            let corner = Int(values[0].rounded())
            if let index = SurfaceOutline.cornerHandleIndex(of: surface.shape, corner: corner) {
                let point = SurfaceOutline.handles(of: surface.shape)[index] + delta
                surface.shape = SurfaceOutline.shape(surface.shape, movingHandle: index, to: point)
                state.focusedHandleIndex = state.selectedSurfaceID == surface.id ? index : state.focusedHandleIndex
            } else {
                surface.shape = surface.shape.translated(by: delta)
            }
            state.updateSurface(surface, undoingFrom: original, actionName: L("Nudge Surface"))
            return
        case "rotate":
            // 引数: 角度 (度、正で反時計回り)
            guard let value, !surface.isLocked else { return }
            let center = ShapeTransform.center(of: surface.shape.allPoints)
            surface.shape = surface.shape.rotated(by: value * .pi / 180, around: center, aspect: aspectRatio(for: surface, in: document))
            state.updateSurface(surface, undoingFrom: original, actionName: L("Rotate Surface"))
            return
        case "scale":
            // 引数: 倍率 (1.1 で 10% 大きく)
            guard let value, value > 0, !surface.isLocked else { return }
            let center = ShapeTransform.center(of: surface.shape.allPoints)
            surface.shape = surface.shape.scaled(by: SIMD2(value, value), around: center)
            state.updateSurface(surface, undoingFrom: original, actionName: L("Scale Surface"))
            return
        default:
            return
        }
        // 不透明度と表示はライブ操作なので Undo には載せない
        state.previewSurface(surface)
    }

    /// 面が載る出力のピクセル数。決まらなければ編集中の出力、最初の出力、1920×1080 の順。
    private static func pixelSize(for surface: Surface, in document: KasaneDocument) -> (width: Double, height: Double) {
        let outputs = document.outputManager
        let output = [surface.outputID, document.state.editingOutputID].compactMap { $0 }.compactMap { outputs.output(id: $0) }.first
            ?? outputs.savedOutputs.first
        guard let output, output.pixelWidth > 0, output.pixelHeight > 0 else { return (1920, 1080) }
        return (Double(output.pixelWidth), Double(output.pixelHeight))
    }

    private static func aspectRatio(for surface: Surface, in document: KasaneDocument) -> Double {
        let size = pixelSize(for: surface, in: document)
        return size.width / size.height
    }

    /// Web リモコンに返す、いまの状態。
    static func snapshot() -> [String: Any] {
        guard let document else { return [:] }
        let state = document.state
        let activeNumber = state.activeSceneID.flatMap { id in state.scenes.firstIndex { $0.id == id } }.map { $0 + 1 }
        return [
            "scenes": state.scenes.enumerated().map { ["number": $0.offset + 1, "name": $0.element.name, "fade": $0.element.fadeDuration] },
            "activeScene": activeNumber ?? 0,
            "blackout": state.isBlackedOut,
            "pattern": state.showsAlignmentPattern,
            "controls": state.showsControlsInOutput,
            "paused": state.isPlaybackPaused,
            "live": state.isLive,
            "brightness": document.outputManager.savedOutputs.map(\.brightness).min() ?? 1,
            // 手前から
            "surfaces": state.surfaces.reversed().map { ["name": $0.name, "locked": $0.isLocked, "visible": $0.isVisible] },
            "selected": state.selectedSurface?.name ?? "",
            "document": document.displayName ?? "",
        ]
    }
}

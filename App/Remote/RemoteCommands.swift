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
        let value = arguments.first?.doubleValue

        func flag(_ current: Bool) -> Bool {
            value.map { $0 > 0.5 } ?? !current
        }

        switch head {
        case "scene":
            let number = parts.count > 1 ? Int(parts[1]) : value.map { Int($0) }
            guard let number, state.scenes.indices.contains(number - 1) else { return }
            state.applyScene(id: state.scenes[number - 1].id)
        case "blackout":
            state.isBlackedOut = flag(state.isBlackedOut)
        case "pattern":
            state.showsAlignmentPattern = flag(state.showsAlignmentPattern)
        case "controls":
            state.showsControlsInOutput = flag(state.showsControlsInOutput)
        case "play":
            if state.isPlaybackPaused { state.togglePlayback() }
        case "pause":
            if state.isLive, !state.isPlaybackPaused { state.togglePlayback() }
        case "playpause":
            state.togglePlayback()
        case "brightness":
            guard let value else { return }
            for output in outputs.savedOutputs {
                outputs.updateOutput(id: output.id) { $0.brightness = min(max(value, 0), 1) }
            }
        case "output":
            guard parts.count >= 3, let value, let output = outputs.savedOutputs.first(where: { $0.name == parts[1] }) else { return }
            if parts[2] == "brightness" {
                outputs.updateOutput(id: output.id) { $0.brightness = min(max(value, 0), 1) }
            }
        case "surface":
            guard parts.count >= 3, var surface = state.surfaces.first(where: { $0.name == parts[1] }) else { return }
            switch parts[2] {
            case "opacity":
                guard let value else { return }
                surface.opacity = min(max(value, 0), 1)
            case "visible":
                surface.isVisible = flag(surface.isVisible)
            default:
                return
            }
            // ライブ操作なので Undo には載せない
            state.previewSurface(surface)
        default:
            break
        }
    }

    /// Web リモコンや MIDI に返す、いまの状態。
    static func snapshot() -> [String: Any] {
        guard let document else { return [:] }
        let state = document.state
        return [
            "scenes": state.scenes.enumerated().map { ["number": $0.offset + 1, "name": $0.element.name] },
            "blackout": state.isBlackedOut,
            "pattern": state.showsAlignmentPattern,
            "paused": state.isPlaybackPaused,
            "live": state.isLive,
            "brightness": document.outputManager.savedOutputs.map(\.brightness).min() ?? 1,
            "document": document.displayName,
        ]
    }
}

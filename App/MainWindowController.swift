import AppKit

/// 書類のメインウィンドウ。マッピングキャンバスを持つ。
@MainActor
final class MainWindowController: NSWindowController, MappingStateObserver {
    private let state: MappingState

    init(document: KasaneDocument) {
        state = document.state

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1100, height: 700),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.minSize = NSSize(width: 640, height: 400)
        window.center()

        super.init(window: window)

        shouldCloseDocument = true
        windowFrameAutosaveName = "MainWindow"

        let canvas = MappingCanvasView(
            frame: window.contentLayoutRect,
            state: state,
            renderer: AppServices.shared.renderer
        )
        canvas.autoresizingMask = [.width, .height]
        canvas.onOpenVideo = { [weak document] url in
            document?.loadVideo(url: url)
        }
        window.contentView = canvas
        window.makeFirstResponder(canvas)

        state.addObserver(self)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func windowTitle(forDocumentDisplayName displayName: String) -> String {
        var title = displayName
        if let surface = state.selectedSurface {
            let sourceName = surface.sourceID.flatMap { state.source(id: $0)?.name } ?? "No Source"
            title += " – \(surface.name): \(sourceName)"
        }
        if state.isPlaybackPaused {
            title += " (Paused)"
        }
        return title
    }

    func mappingStateDidChange(_ state: MappingState) {
        synchronizeWindowTitleWithDocumentName()
    }
}

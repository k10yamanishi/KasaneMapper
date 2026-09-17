import AppKit

@MainActor
final class MainWindowController: NSWindowController, MappingStateObserver {
    private let state: MappingState

    init(state: MappingState, renderer: QuadRenderer, openVideo: @escaping @MainActor (URL) -> Void) {
        self.state = state

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1100, height: 700),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.minSize = NSSize(width: 640, height: 400)
        window.center()
        window.setFrameAutosaveName("MainWindow")

        super.init(window: window)

        let canvas = MappingCanvasView(frame: window.contentLayoutRect, state: state, renderer: renderer)
        canvas.autoresizingMask = [.width, .height]
        canvas.onOpenVideo = openVideo
        window.contentView = canvas
        window.makeFirstResponder(canvas)

        state.addObserver(self)
        updateTitle()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    func mappingStateDidChange(_ state: MappingState) {
        updateTitle()
    }

    private func updateTitle() {
        var title = "Kasane Mapper – \(state.source.displayName)"
        if state.source.isPaused {
            title += " (Paused)"
        }
        window?.title = title
    }
}

import AppKit

@MainActor
final class MainWindowController: NSWindowController {
    init(state: MappingState, renderer: QuadRenderer) {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1100, height: 700),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Kasane Mapper"
        window.minSize = NSSize(width: 640, height: 400)
        window.center()
        window.setFrameAutosaveName("MainWindow")

        super.init(window: window)

        let canvas = MappingCanvasView(frame: window.contentLayoutRect, state: state, renderer: renderer)
        canvas.autoresizingMask = [.width, .height]
        window.contentView = canvas
        window.makeFirstResponder(canvas)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }
}

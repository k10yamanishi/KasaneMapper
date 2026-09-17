import AppKit
import SwiftUI

/// 書類のメインウィンドウ。
///
/// 左にサーフェスと素材のサイドバー、中央に Input | Output のキャンバス、右にインスペクタの 3 列構成。
@MainActor
final class MainWindowController: NSWindowController, MappingStateObserver, NSToolbarDelegate {
    private let state: MappingState
    private let observation: StateObservation
    private var outputCanvas: MappingCanvasView?

    init(document: KasaneDocument) {
        state = document.state
        observation = StateObservation(state: document.state)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1400, height: 800),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.minSize = NSSize(width: 900, height: 500)
        window.center()
        window.toolbarStyle = .unified

        super.init(window: window)

        shouldCloseDocument = true
        windowFrameAutosaveName = "MainWindow"

        let renderer = AppServices.shared.renderer

        // 中央: Input | Output
        let inputCanvas = InputCanvasView(frame: .zero, state: state, renderer: renderer)
        let outputCanvas = MappingCanvasView(frame: .zero, state: state, renderer: renderer)
        outputCanvas.onOpenVideo = { [weak document] url in
            document?.loadVideo(url: url)
        }
        self.outputCanvas = outputCanvas

        let editorSplit = NSSplitViewController()
        editorSplit.splitView.isVertical = true
        editorSplit.splitView.dividerStyle = .thin
        let inputItem = NSSplitViewItem(viewController: PaneViewController(title: "INPUT", canvas: inputCanvas))
        inputItem.canCollapse = true
        inputItem.minimumThickness = 200
        let outputItem = NSSplitViewItem(viewController: PaneViewController(title: "OUTPUT", canvas: outputCanvas))
        outputItem.canCollapse = true
        outputItem.minimumThickness = 300
        editorSplit.addSplitViewItem(inputItem)
        editorSplit.addSplitViewItem(outputItem)

        // 左右: サイドバーとインスペクタ (SwiftUI)
        let sidebar = NSHostingController(rootView: SidebarView(observation: observation))
        let inspector = NSHostingController(rootView: InspectorView(observation: observation))

        let root = NSSplitViewController()
        let sidebarItem = NSSplitViewItem(sidebarWithViewController: sidebar)
        sidebarItem.minimumThickness = 180
        sidebarItem.maximumThickness = 320
        let contentItem = NSSplitViewItem(viewController: editorSplit)
        contentItem.minimumThickness = 500
        let inspectorItem = NSSplitViewItem(inspectorWithViewController: inspector)
        inspectorItem.minimumThickness = 240
        inspectorItem.maximumThickness = 360
        root.addSplitViewItem(sidebarItem)
        root.addSplitViewItem(contentItem)
        root.addSplitViewItem(inspectorItem)

        window.contentViewController = root
        window.toolbar = makeToolbar()
        window.makeFirstResponder(outputCanvas)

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

    // MARK: - Toolbar

    private func makeToolbar() -> NSToolbar {
        let toolbar = NSToolbar(identifier: "MainWindowToolbar")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = false
        return toolbar
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.toggleSidebar, .sidebarTrackingSeparator, .flexibleSpace, .toggleInspector]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }
}

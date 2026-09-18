import AppKit
import SwiftUI

/// 書類のメインウィンドウ。
///
/// 左にサーフェスと素材のサイドバー、中央に Input | Output のキャンバス、右にインスペクタの 3 列構成。
@MainActor
final class MainWindowController: NSWindowController, MappingStateObserver, NSToolbarDelegate, NSMenuDelegate {
    private let state: MappingState
    private let outputManager: OutputManager
    private let observation: StateObservation
    private var outputCanvas: MappingCanvasView?
    private let outputPopUp = NSPopUpButton(frame: .zero, pullsDown: false)
    /// OUTPUT ペインの見出しに出す接続状態 (出力なし / 出力中: 名前)。
    private let outputStatusLabel = NSTextField(labelWithString: "")

    init(document: KasaneDocument) {
        state = document.state
        outputManager = document.outputManager
        observation = document.observation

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
        outputCanvas.onOpenMedia = { [weak document] url in
            document?.loadMedia(url: url)
        }
        outputCanvas.outputAspectRatio = { [weak self] in
            guard let self, let id = self.state.editingOutputID, let output = self.outputManager.output(id: id) else { return nil }
            return Double(output.pixelWidth) / Double(max(output.pixelHeight, 1))
        }
        outputCanvas.outputEdgeBlend = { [weak self] in
            guard let self, let id = self.state.editingOutputID else { return nil }
            return self.outputManager.output(id: id)?.edgeBlend
        }
        self.outputCanvas = outputCanvas
        // 新規書類だけ初回ガイドを出す
        outputCanvas.showsGuide = document.fileURL == nil
        outputManager.onPreview = { [weak outputCanvas] in
            outputCanvas?.needsDisplay = true
        }

        let editorSplit = NSSplitViewController()
        editorSplit.splitView.isVertical = true
        editorSplit.splitView.dividerStyle = .thin
        let inputItem = NSSplitViewItem(viewController: PaneViewController(title: L("INPUT"), canvas: inputCanvas))
        inputItem.canCollapse = true
        inputItem.minimumThickness = 200
        outputPopUp.controlSize = .small
        outputPopUp.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        outputPopUp.menu?.delegate = self
        outputPopUp.target = self
        outputPopUp.action = #selector(selectEditingOutput(_:))
        rebuildOutputPopUp()
        outputStatusLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        outputStatusLabel.textColor = .secondaryLabelColor
        outputStatusLabel.lineBreakMode = .byTruncatingTail
        outputStatusLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        updateOutputStatus()
        let accessory = NSStackView(views: [outputStatusLabel, outputPopUp])
        accessory.orientation = .horizontal
        accessory.spacing = 10
        let outputItem = NSSplitViewItem(viewController: PaneViewController(title: L("OUTPUT"), canvas: outputCanvas, accessory: accessory))
        outputItem.canCollapse = true
        outputItem.minimumThickness = 300
        editorSplit.addSplitViewItem(inputItem)
        editorSplit.addSplitViewItem(outputItem)

        // 左右: サイドバーとインスペクタ (SwiftUI)
        let sidebar = NSHostingController(rootView: SidebarView(observation: observation))
        // インスペクタはサイドバーと同じ素材 (半透明) に載せ、ツールバー下まで伸ばして左右の見た目を揃える
        let inspectorHost = NSHostingController(rootView: InspectorView(observation: observation))
        let inspector = MaterialContainerViewController(content: inspectorHost, material: .sidebar)

        let root = NSSplitViewController()
        let sidebarItem = NSSplitViewItem(sidebarWithViewController: sidebar)
        sidebarItem.minimumThickness = 200
        sidebarItem.maximumThickness = 340
        let contentItem = NSSplitViewItem(viewController: editorSplit)
        contentItem.minimumThickness = 500
        let inspectorItem = NSSplitViewItem(inspectorWithViewController: inspector)
        inspectorItem.minimumThickness = 240
        inspectorItem.maximumThickness = 340
        root.addSplitViewItem(sidebarItem)
        root.addSplitViewItem(contentItem)
        root.addSplitViewItem(inspectorItem)

        window.contentViewController = root
        window.toolbar = makeToolbar()
        window.makeFirstResponder(outputCanvas)

        state.addObserver(self)
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(outputsDidChange(_:)),
            name: OutputManager.didChangeNotification,
            object: outputManager
        )
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func windowTitle(forDocumentDisplayName displayName: String) -> String {
        var title = displayName
        if let surface = state.selectedSurface {
            let sourceName = surface.sourceID.flatMap { state.source(id: $0)?.name } ?? L("No Source")
            title += " – \(surface.name): \(sourceName)"
        }
        if state.isPlaybackPaused {
            title += " " + L("(Paused)")
        }
        if state.isBlackedOut {
            title += " " + L("(Blackout)")
        }
        return title
    }

    func mappingStateDidChange(_ state: MappingState) {
        synchronizeWindowTitleWithDocumentName()
        syncOutputPopUpSelection()
    }

    /// ドラッグ中はタイトルもポップアップも変わらないので何もしない。
    func mappingStateDidPreview(_ state: MappingState) {}

    // MARK: - Output selection (OUTPUT ペインの見出し)

    @objc private func outputsDidChange(_ notification: Notification) {
        // 編集中の出力が消えたら「全出力」に戻す
        if let id = state.editingOutputID, outputManager.output(id: id) == nil {
            state.editingOutputID = nil
        }
        rebuildOutputPopUp()
        updateOutputStatus()
        outputCanvas?.needsDisplay = true
    }

    /// 出力ウィンドウが開いているディスプレイの名前を見出しに出す。開いていなければその旨を出す。
    private func updateOutputStatus() {
        let names = DisplayInfo.connected().filter { outputManager.isEnabled($0) }.map(\.name)
        if names.isEmpty {
            outputStatusLabel.stringValue = L("No Output")
            outputStatusLabel.textColor = .secondaryLabelColor
            outputStatusLabel.toolTip = L("Choose a display in the Output menu to project.")
        } else {
            outputStatusLabel.stringValue = "● " + names.joined(separator: ", ")
            outputStatusLabel.textColor = .systemGreen
            outputStatusLabel.toolTip = String(format: L("Output: %@"), names.joined(separator: ", "))
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        rebuildOutputPopUp()
    }

    private func rebuildOutputPopUp() {
        outputPopUp.removeAllItems()
        for choice in outputManager.choices() {
            outputPopUp.addItem(withTitle: choice.title)
            outputPopUp.lastItem?.representedObject = choice.key
        }
        syncOutputPopUpSelection()
    }

    private func syncOutputPopUpSelection() {
        let key = outputManager.choiceKey(for: state.editingOutputID)
        let index = outputPopUp.itemArray.firstIndex { ($0.representedObject as? String) == key } ?? 0
        if outputPopUp.indexOfSelectedItem != index {
            outputPopUp.selectItem(at: index)
        }
    }

    @objc private func selectEditingOutput(_ sender: NSPopUpButton) {
        guard let key = sender.selectedItem?.representedObject as? String else { return }
        state.editingOutputID = outputManager.outputID(forChoiceKey: key)
        syncOutputPopUpSelection()
    }

    // MARK: - Zoom (表示メニュー)

    @objc func zoomIn(_ sender: Any?) { outputCanvas?.zoomIn() }
    @objc func zoomOut(_ sender: Any?) { outputCanvas?.zoomOut() }
    @objc func zoomToFit(_ sender: Any?) { outputCanvas?.zoomToFit() }

    @objc func toggleXRay(_ sender: Any?) {
        outputCanvas?.isXRay.toggle()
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
        [.toggleSidebar, .sidebarTrackingSeparator, .flexibleSpace, .inspectorTrackingSeparator, .toggleInspector]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }
}

extension MainWindowController: NSMenuItemValidation {
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(toggleXRay(_:)) {
            item.state = (outputCanvas?.isXRay ?? false) ? .on : .off
        }
        return true
    }
}

/// 子ビューコントローラを NSVisualEffectView に載せる。サイドバーとインスペクタの素材を揃えるために使う。
@MainActor
final class MaterialContainerViewController: NSViewController {
    private let content: NSViewController
    private let material: NSVisualEffectView.Material

    init(content: NSViewController, material: NSVisualEffectView.Material) {
        self.content = content
        self.material = material
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func loadView() {
        let effect = NSVisualEffectView()
        effect.material = material
        effect.blendingMode = .behindWindow
        effect.state = .followsWindowActiveState
        addChild(content)
        let child = content.view
        child.translatesAutoresizingMaskIntoConstraints = false
        effect.addSubview(child)
        NSLayoutConstraint.activate([
            child.leadingAnchor.constraint(equalTo: effect.leadingAnchor),
            child.trailingAnchor.constraint(equalTo: effect.trailingAnchor),
            child.topAnchor.constraint(equalTo: effect.topAnchor),
            child.bottomAnchor.constraint(equalTo: effect.bottomAnchor),
        ])
        view = effect
    }
}

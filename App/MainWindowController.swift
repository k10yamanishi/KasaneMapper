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
    private var rootSplit: NSSplitViewController?
    /// OUTPUT ペインの見出しのタブ。「すべて」+ 出力 (ディスプレイ) ごと。● は全画面で映っている出力。
    private let outputTabs = NSSegmentedControl()
    private var outputTabKeys: [String] = []
    /// 出力ごとに「全画面で映す / 閉じる」を切り替えるメニューのボタン。
    private let outputActionsButton = NSButton()
    private let outputActionsMenu = NSMenu()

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
        // 書類をタブにまとめない (タブは出力の切り替えに使う)
        window.tabbingMode = .disallowed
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
        outputTabs.controlSize = .small
        outputTabs.segmentStyle = .automatic
        outputTabs.trackingMode = .selectOne
        outputTabs.target = self
        outputTabs.action = #selector(selectOutputTab(_:))
        outputActionsButton.image = NSImage(systemSymbolName: "display", accessibilityDescription: L("Outputs"))
        outputActionsButton.bezelStyle = .accessoryBarAction
        outputActionsButton.controlSize = .small
        outputActionsButton.toolTip = L("Turn the fullscreen output of each display on or off")
        outputActionsButton.target = self
        outputActionsButton.action = #selector(showOutputActions(_:))
        outputActionsMenu.delegate = self
        outputActionsMenu.autoenablesItems = false
        rebuildOutputTabs()
        let accessory = NSStackView(views: [outputTabs, outputActionsButton])
        accessory.orientation = .horizontal
        accessory.spacing = 6
        let outputItem = NSSplitViewItem(viewController: PaneViewController(title: L("OUTPUT"), canvas: outputCanvas, accessory: accessory))
        outputItem.canCollapse = true
        outputItem.minimumThickness = 300
        editorSplit.addSplitViewItem(inputItem)
        editorSplit.addSplitViewItem(outputItem)

        // 左右: サイドバーとインスペクタ (SwiftUI)
        let sidebar = NSHostingController(rootView: SidebarView(observation: observation))
        // インスペクタも「サイドバー」として置く。macOS 26 ではサイドバーだけが角丸で浮いたカードになるので、右側も同じ扱いにして左右を揃える
        let inspector = NSHostingController(rootView: InspectorView(observation: observation))

        let root = NSSplitViewController()
        rootSplit = root
        let sidebarItem = NSSplitViewItem(sidebarWithViewController: sidebar)
        sidebarItem.minimumThickness = 200
        sidebarItem.maximumThickness = 340
        let contentItem = NSSplitViewItem(viewController: editorSplit)
        contentItem.minimumThickness = 500
        let inspectorItem = NSSplitViewItem(sidebarWithViewController: inspector)
        inspectorItem.minimumThickness = 250
        inspectorItem.maximumThickness = 350
        inspectorItem.canCollapse = true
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
        syncOutputTabSelection()
    }

    /// ドラッグ中はタイトルもポップアップも変わらないので何もしない。
    func mappingStateDidPreview(_ state: MappingState) {}

    // MARK: - Output tabs (OUTPUT ペインの見出し)

    @objc private func outputsDidChange(_ notification: Notification) {
        // 編集中の出力が消えたら「すべて」に戻す
        if let id = state.editingOutputID, outputManager.output(id: id) == nil {
            state.editingOutputID = nil
        }
        rebuildOutputTabs()
        outputCanvas?.needsDisplay = true
    }

    /// タブを作り直す。「すべて」+ 登録済みの出力 (映っていれば ●) + 未登録の接続中ディスプレイ。
    private func rebuildOutputTabs() {
        let choices = outputManager.choices()
        outputTabKeys = choices.map(\.key)
        outputTabs.segmentCount = choices.count
        for (index, choice) in choices.enumerated() {
            outputTabs.setLabel(tabTitle(for: choice), forSegment: index)
            outputTabs.setToolTip(choice.title, forSegment: index)
        }
        syncOutputTabSelection()
    }

    private func tabTitle(for choice: OutputManager.Choice) -> String {
        if choice.key == "all" { return L("All") }
        if choice.key.hasPrefix("output:"), let id = UUID(uuidString: String(choice.key.dropFirst("output:".count))),
           let output = outputManager.output(id: id) {
            return output.isEnabled ? "● " + output.name : output.name
        }
        if choice.key.hasPrefix("display:") {
            let key = String(choice.key.dropFirst("display:".count))
            if let display = DisplayInfo.connected().first(where: { $0.key == key }) {
                return display.name
            }
        }
        return choice.title
    }

    private func syncOutputTabSelection() {
        let key = outputManager.choiceKey(for: state.editingOutputID)
        let index = outputTabKeys.firstIndex(of: key) ?? 0
        if outputTabs.segmentCount > index, outputTabs.selectedSegment != index {
            outputTabs.selectedSegment = index
        }
    }

    @objc private func selectOutputTab(_ sender: NSSegmentedControl) {
        guard outputTabKeys.indices.contains(sender.selectedSegment) else { return }
        // 未登録のディスプレイのタブを選ぶとここで登録される (映すかどうかはボタンから)
        state.editingOutputID = outputManager.outputID(forChoiceKey: outputTabKeys[sender.selectedSegment])
        syncOutputTabSelection()
    }

    @objc private func showOutputActions(_ sender: NSButton) {
        outputActionsMenu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + 4), in: sender)
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let displays = DisplayInfo.connected()
        if displays.isEmpty {
            let item = NSMenuItem(title: L("No Displays"), action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
        }
        for display in displays {
            let item = NSMenuItem(title: String(format: L("Project on %@"), display.name), action: #selector(toggleOutputDisplay(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = display
            item.state = outputManager.isEnabled(display) ? .on : .off
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let close = NSMenuItem(title: L("Close All Outputs"), action: #selector(KasaneDocument.closeAllOutputs(_:)), keyEquivalent: "")
        close.isEnabled = outputManager.hasOutputs
        menu.addItem(close)
    }

    @objc private func toggleOutputDisplay(_ sender: NSMenuItem) {
        guard let display = sender.representedObject as? DisplayInfo else { return }
        NSApp.sendAction(#selector(OutputMenuController.toggleDisplay(_:)), to: nil, from: sender)
        if outputManager.isEnabled(display) == (sender.state == .on) {
            // メニューバーの Output メニューと同じ経路が使えなかったときの保険
            outputManager.toggle(display)
        }
    }

    // MARK: - Panels (表示メニューとツールバー)

    /// 左右ともサイドバー扱いなので、AppKit 標準の toggleSidebar / toggleInspector (inspector 扱いの項目を探す) は使わず自前で畳む。
    @objc func toggleSidebarPanel(_ sender: Any?) {
        guard let item = rootSplit?.splitViewItems.first else { return }
        item.animator().isCollapsed.toggle()
    }

    @objc func toggleInspectorPanel(_ sender: Any?) {
        guard let items = rootSplit?.splitViewItems, items.count >= 3, let item = items.last else { return }
        item.animator().isCollapsed.toggle()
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

    private static let sidebarToggleID = NSToolbarItem.Identifier("kasane.toggleSidebar")
    private static let inspectorToggleID = NSToolbarItem.Identifier("kasane.toggleInspector")

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [Self.sidebarToggleID, .sidebarTrackingSeparator, .flexibleSpace, Self.inspectorToggleID]
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier, willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        switch identifier {
        case Self.sidebarToggleID:
            return makeToggleItem(identifier, symbol: "sidebar.leading", label: L("Toggle Sidebar"), action: #selector(toggleSidebarPanel(_:)))
        case Self.inspectorToggleID:
            return makeToggleItem(identifier, symbol: "sidebar.trailing", label: L("Toggle Inspector"), action: #selector(toggleInspectorPanel(_:)))
        default:
            return nil
        }
    }

    private func makeToggleItem(_ identifier: NSToolbarItem.Identifier, symbol: String, label: String, action: Selector) -> NSToolbarItem {
        let item = NSToolbarItem(itemIdentifier: identifier)
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
        item.label = label
        item.toolTip = label
        item.target = self
        item.action = action
        item.isBordered = true
        return item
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

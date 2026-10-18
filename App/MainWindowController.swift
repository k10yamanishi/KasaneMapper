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
    private var sidebarView: NSView?
    private var inputSplitItem: NSSplitViewItem?
    /// 集中モードに入る前のサイドバー / インスペクタの畳み状態。nil なら集中モードではない。
    private var panelsBeforeFocusMode: (sidebar: Bool, inspector: Bool)?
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
            // 中身をツールバーの下まで伸ばす。macOS 27 はサイドバーのある分割ビューにツールバーの背景を「中身の上端」から置くので、
            // 伸ばしていないとその背景がツールバーの 1 段下 (ペインの見出しとインスペクタの先頭) に重なって隠してしまう。
            // 各ペインは safe area (ツールバーの下) から並べる
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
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
        inputCanvas.onOpenMedia = { [weak document] url in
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
        outputCanvas.outputPixelSize = { [weak self] in
            guard let self else { return nil }
            let output = self.state.editingOutputID.flatMap { self.outputManager.output(id: $0) } ?? self.outputManager.savedOutputs.first
            guard let output, output.pixelWidth > 0, output.pixelHeight > 0 else { return nil }
            return (output.pixelWidth, output.pixelHeight)
        }
        outputCanvas.outputBrightness = { [weak self] in
            guard let self, let id = self.state.editingOutputID else { return nil }
            return self.outputManager.output(id: id)?.brightness
        }
        self.outputCanvas = outputCanvas
        // 新規書類だけ初回ガイドを出す
        outputCanvas.showsGuide = document.fileURL == nil
        outputManager.onPreview = { [weak outputCanvas] in
            outputCanvas?.needsDisplay = true
        }

        let editorSplit = WideDividerSplitViewController()
        editorSplit.splitView.isVertical = true
        editorSplit.splitView.dividerStyle = .thin
        let inputItem = NSSplitViewItem(viewController: PaneViewController(title: L("INPUT"), canvas: inputCanvas))
        inputItem.canCollapse = true
        inputItem.minimumThickness = 200
        inputSplitItem = inputItem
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
        // SwiftUI の大きさをウィンドウに一切伝えない。理想の大きさを伝えると面の選択を外したときにウィンドウが縦に縮み、
        // 最小の大きさを伝えると、ドラッグ中の描き直しで見積もりが変わるたびにウィンドウの幅が変わる。
        // そのかわり、インスペクタの行は欄の既定の幅 (250pt) に収まる形にする (収まらないとフォームが欄の外へはみ出す)
        sidebar.sizingOptions = []
        inspector.sizingOptions = []
        sidebarView = sidebar.view

        let root = WideDividerSplitViewController()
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

    /// タブを作り直す。「すべて」+ いまつながっているディスプレイ (映っていれば ●) + 書類に残っているがつながっていない出力 (未接続)。
    /// つながっているディスプレイは最初から並ぶ。タブを選んだだけでは映らず、書類にも残らない (映す / 面を割り当てる / 設定を変えると残る)。
    private func rebuildOutputTabs() {
        var entries: [(key: String, title: String, tip: String)] = [("all", L("All"), L("All Outputs"))]
        for display in DisplayInfo.connected() {
            if let output = outputManager.output(for: display) {
                let projecting = outputManager.isProjecting(output)
                entries.append((
                    "output:\(output.id.uuidString)",
                    projecting ? "● " + output.name : output.name,
                    "\(output.name)  \(output.pixelWidth)×\(output.pixelHeight)" + (projecting ? "  " + L("(projecting)") : "")
                ))
            } else {
                entries.append(("display:\(display.key)", display.name, "\(display.name)  \(display.pixelWidth)×\(display.pixelHeight)"))
            }
        }
        for output in outputManager.savedOutputs where !outputManager.isConnected(output) {
            entries.append((
                "output:\(output.id.uuidString)",
                output.name + " " + L("(not connected)"),
                "\(output.name)  \(output.pixelWidth)×\(output.pixelHeight)  " + L("(not connected)")
            ))
        }
        outputTabKeys = entries.map(\.key)
        outputTabs.segmentCount = entries.count
        for (index, entry) in entries.enumerated() {
            outputTabs.setLabel(entry.title, forSegment: index)
            outputTabs.setToolTip(entry.tip, forSegment: index)
        }
        syncOutputTabSelection()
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
        // 未登録のディスプレイはここで仮に登録される。映さず、面も割り当てなければ保存されない
        state.editingOutputID = outputManager.outputID(forChoiceKey: outputTabKeys[sender.selectedSegment])
        syncOutputTabSelection()
    }

    @objc private func showOutputActions(_ sender: NSButton) {
        outputActionsMenu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + 4), in: sender)
    }

    /// 右端のボタンのメニュー。つながっているディスプレイごとに「〜に映す」のオン / オフ、
    /// 書類に残っている出力ごとに「書類から外す」、最後に「すべての出力を閉じる」。
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let displays = DisplayInfo.connected()
        if displays.isEmpty {
            let item = NSMenuItem(title: L("No Displays"), action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
        }
        for display in displays {
            let title = String(format: L("Project on %@"), outputManager.output(for: display)?.name ?? display.name)
            let item = NSMenuItem(title: title, action: #selector(toggleOutputDisplay(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = display
            item.state = outputManager.isEnabled(display) ? .on : .off
            menu.addItem(item)
        }
        let outputs = outputManager.savedOutputs
        if !outputs.isEmpty {
            menu.addItem(.separator())
            for output in outputs {
                let item = NSMenuItem(title: String(format: L("Remove %@ from Document"), output.name), action: #selector(removeOutput(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = output.id
                menu.addItem(item)
            }
        }
        menu.addItem(.separator())
        let close = NSMenuItem(title: L("Close All Outputs"), action: #selector(KasaneDocument.closeAllOutputs(_:)), keyEquivalent: "")
        close.isEnabled = outputManager.hasOutputs
        menu.addItem(close)
    }

    /// 出力を書類から外す。割り当てていた面は「すべての出力」に戻す。
    @objc private func removeOutput(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID else { return }
        state.detachSurfaces(fromOutput: id)
        outputManager.unregister(id: id)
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

    /// キーボードのフォーカスが左のサイドバー (面と素材の一覧) にあるか。Delete で素材を外すかどうかの判断に使う。
    var isSidebarFocused: Bool {
        guard let sidebarView, let responder = window?.firstResponder as? NSView else { return false }
        return responder.isDescendant(of: sidebarView)
    }

    /// 左右ともサイドバー扱いなので、AppKit 標準の toggleSidebar / toggleInspector (inspector 扱いの項目を探す) は使わず自前で畳む。
    @objc func toggleSidebarPanel(_ sender: Any?) {
        guard let item = rootSplit?.splitViewItems.first else { return }
        item.animator().isCollapsed.toggle()
    }

    @objc func toggleInspectorPanel(_ sender: Any?) {
        guard let items = rootSplit?.splitViewItems, items.count >= 3, let item = items.last else { return }
        item.animator().isCollapsed.toggle()
    }

    /// 集中モード: サイドバーとインスペクタを一度に畳み、もう一度で元の状態に戻す。
    @objc func toggleFocusMode(_ sender: Any?) {
        guard let items = rootSplit?.splitViewItems, items.count >= 3, let sidebar = items.first, let inspector = items.last else { return }
        if let saved = panelsBeforeFocusMode {
            sidebar.animator().isCollapsed = saved.sidebar
            inspector.animator().isCollapsed = saved.inspector
            panelsBeforeFocusMode = nil
        } else {
            panelsBeforeFocusMode = (sidebar.isCollapsed, inspector.isCollapsed)
            sidebar.animator().isCollapsed = true
            inspector.animator().isCollapsed = true
        }
    }

    /// 入力ペインだけを畳んで、出力ペインを広く使う。
    @objc func toggleInputPane(_ sender: Any?) {
        inputSplitItem?.animator().isCollapsed.toggle()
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
        } else if item.action == #selector(toggleFocusMode(_:)) {
            item.state = panelsBeforeFocusMode != nil ? .on : .off
        } else if item.action == #selector(toggleInputPane(_:)) {
            item.state = (inputSplitItem?.isCollapsed ?? false) ? .off : .on
        }
        return true
    }
}

/// 区切り線をつかみやすくした分割ビュー。
///
/// 入力 | 出力の線は細く (thin)、サイドバーとインスペクタとの境目は幅 0 なので、そのままだとつかめる範囲が数ピクセルしかない。
/// 線の左右 5pt ずつまでドラッグできるようにする。キャンバスは縁 6pt ではカーソルを上書きしない (CanvasEdge)。
@MainActor
final class WideDividerSplitViewController: NSSplitViewController {
    static let grabMargin: CGFloat = 5

    override func splitView(_ splitView: NSSplitView, effectiveRect proposedEffectiveRect: NSRect, forDrawnRect drawnRect: NSRect, ofDividerAt dividerIndex: Int) -> NSRect {
        let rect = super.splitView(splitView, effectiveRect: proposedEffectiveRect, forDrawnRect: drawnRect, ofDividerAt: dividerIndex)
        let margin = Self.grabMargin
        if splitView.isVertical {
            let midX = drawnRect.midX
            return rect.union(NSRect(x: midX - margin, y: drawnRect.minY, width: margin * 2, height: drawnRect.height))
        }
        let midY = drawnRect.midY
        return rect.union(NSRect(x: drawnRect.minX, y: midY - margin, width: drawnRect.width, height: margin * 2))
    }
}

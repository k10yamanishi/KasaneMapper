import KasaneCore
import AppKit
import UniformTypeIdentifiers

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var outputMenu: OutputMenuController!
    private var syphonMenu: SyphonMenuController!
    private var cameraMenu: CameraMenuController!

    private var currentDocument: KasaneDocument? {
        NSDocumentController.shared.currentDocument as? KasaneDocument
    }

    func applicationWillFinishLaunching(_ notification: Notification) {
        do {
            AppServices.shared = try AppServices()
        } catch {
            fatalError("Failed to set up Metal: \(error)")
        }

        outputMenu = OutputMenuController(
            currentManager: { [weak self] in self?.currentDocument?.outputManager },
            currentState: { [weak self] in self?.currentDocument?.state }
        )
        syphonMenu = SyphonMenuController(
            device: AppServices.shared.device,
            currentServerUUID: { [weak self] in
                guard let state = self?.currentDocument?.state else { return nil }
                let source = state.runtimeSource(for: state.selectedSurface?.sourceID) as? SyphonSource
                return source.flatMap { SyphonSource.uuid(of: $0.serverDescription) }
            },
            onSelectServer: { [weak self] description in
                self?.currentDocument?.connectSyphon(serverDescription: description)
            }
        )

        cameraMenu = CameraMenuController { [weak self] device in
            self?.currentDocument?.connectCamera(device)
        }

        NSApp.mainMenu = makeMainMenu()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        RemoteHub.shared.apply()
        NSApp.setActivationPolicy(.regular)
        #if DEBUG
        DebugEventInjector.install()
        DebugScreenPinning.install()
        guard DebugScreenPinning.allowsActivation else { return }
        #endif
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationWillTerminate(_ notification: Notification) {
        syphonMenu?.stopTestServer()
    }

    /// Finder の「このアプリケーションで開く」や `open -a` から。
    /// `.kasane` は書類として開き、動画や画像は最前面の書類に読み込む。
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            if url.pathExtension.lowercased() == "kasane" {
                NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { _, _, error in
                    if let error {
                        NSApp.presentError(error)
                    }
                }
            } else if KasaneDocument.isImportable(url) {
                openMedia(url)
            }
        }
    }

    private func openMedia(_ url: URL) {
        if let document = currentDocument {
            document.loadMedia(url: url)
            return
        }
        do {
            let document = try NSDocumentController.shared.openUntitledDocumentAndDisplay(true)
            (document as? KasaneDocument)?.loadMedia(url: url)
        } catch {
            NSApp.presentError(error)
        }
    }

    // MARK: - Menu

    private func makeMainMenu() -> NSMenu {
        let mainMenu = NSMenu()

        // App
        let appMenu = NSMenu()
        appMenu.addItem(
            withTitle: L("About Kasane Mapper"),
            action: #selector(showAboutPanel(_:)),
            keyEquivalent: ""
        )
        appMenu.addItem(.separator())
        appMenu.addItem(
            withTitle: L("Hide Kasane Mapper"),
            action: #selector(NSApplication.hide(_:)),
            keyEquivalent: "h"
        )
        appMenu.addItem(.separator())
        appMenu.addItem(
            withTitle: L("Quit Kasane Mapper"),
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        let appItem = NSMenuItem()
        appItem.submenu = appMenu
        mainMenu.addItem(appItem)

        // File
        let fileMenu = NSMenu(title: L("File"))
        fileMenu.addItem(withTitle: L("New"), action: #selector(NSDocumentController.newDocument(_:)), keyEquivalent: "n")
        let templateMenu = NSMenu(title: L("New from Template"))
        for template in KasaneDocument.Template.allCases {
            let item = NSMenuItem(title: template.title, action: #selector(newDocumentFromTemplate(_:)), keyEquivalent: "")
            item.representedObject = template.rawValue
            item.target = self
            templateMenu.addItem(item)
        }
        let templateItem = NSMenuItem(title: L("New from Template"), action: nil, keyEquivalent: "")
        templateItem.submenu = templateMenu
        fileMenu.addItem(templateItem)
        fileMenu.addItem(withTitle: L("Open…"), action: #selector(NSDocumentController.openDocument(_:)), keyEquivalent: "o")

        // AppKit が「Clear Menu」を持つサブメニューを最近使った書類で埋める
        let recentMenu = NSMenu(title: L("Open Recent"))
        recentMenu.addItem(
            withTitle: L("Clear Menu"),
            action: #selector(NSDocumentController.clearRecentDocuments(_:)),
            keyEquivalent: ""
        )
        let recentItem = NSMenuItem(title: L("Open Recent"), action: nil, keyEquivalent: "")
        recentItem.submenu = recentMenu
        fileMenu.addItem(recentItem)

        fileMenu.addItem(.separator())
        fileMenu.addItem(withTitle: L("Close"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        fileMenu.addItem(withTitle: L("Save"), action: #selector(NSDocument.save(_:)), keyEquivalent: "s")
        let saveAs = fileMenu.addItem(withTitle: L("Save As…"), action: #selector(NSDocument.saveAs(_:)), keyEquivalent: "S")
        saveAs.keyEquivalentModifierMask = [.command, .shift]
        fileMenu.addItem(withTitle: L("Revert to Saved"), action: #selector(NSDocument.revertToSaved(_:)), keyEquivalent: "")
        fileMenu.addItem(.separator())
        fileMenu.addItem(withTitle: L("Import Media…"), action: #selector(KasaneDocument.importMedia(_:)), keyEquivalent: "i")
        fileMenu.addItem(withTitle: L("Collect Media into Document Folder…"), action: #selector(KasaneDocument.collectMedia(_:)), keyEquivalent: "")
        let fileItem = NSMenuItem()
        fileItem.submenu = fileMenu
        mainMenu.addItem(fileItem)

        // Edit
        let editMenu = NSMenu(title: L("Edit"))
        editMenu.addItem(withTitle: L("Undo"), action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: L("Redo"), action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: L("Cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: L("Copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: L("Paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: L("Select All"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let editItem = NSMenuItem()
        editItem.submenu = editMenu
        mainMenu.addItem(editItem)

        // Source
        let sourceMenu = NSMenu(title: L("Source"))
        sourceMenu.addItem(withTitle: L("Test Pattern"), action: #selector(KasaneDocument.useTestPattern(_:)), keyEquivalent: "t")
        let syphonItem = NSMenuItem(title: L("Syphon"), action: nil, keyEquivalent: "")
        syphonItem.submenu = syphonMenu.menu
        sourceMenu.addItem(syphonItem)
        let cameraItem = NSMenuItem(title: L("Camera"), action: nil, keyEquivalent: "")
        cameraItem.submenu = cameraMenu.menu
        sourceMenu.addItem(cameraItem)
        // 内蔵の生成素材。素材ファイルが無くても「まず映る」ようにする
        let generatorMenu = NSMenu(title: L("Built-in Visuals"))
        for kind in GeneratorKind.allCases {
            let item = NSMenuItem(title: GeneratorSource.name(for: kind), action: #selector(KasaneDocument.useGenerator(_:)), keyEquivalent: "")
            item.representedObject = kind.rawValue
            generatorMenu.addItem(item)
        }
        let generatorItem = NSMenuItem(title: L("Built-in Visuals"), action: nil, keyEquivalent: "")
        generatorItem.submenu = generatorMenu
        sourceMenu.addItem(generatorItem)
        // アプリ同梱の ISF シェーダーのプリセット。自分のシェーダー (.fs) は「素材を読み込む…」から
        let shaderItem = NSMenuItem(title: L("Preset Visuals (ISF)"), action: nil, keyEquivalent: "")
        shaderItem.submenu = Self.makeShaderPresetMenu()
        sourceMenu.addItem(shaderItem)
        sourceMenu.addItem(.separator())
        sourceMenu.addItem(withTitle: L("Remove Unused Sources"), action: #selector(KasaneDocument.removeUnusedSources(_:)), keyEquivalent: "")
        sourceMenu.addItem(.separator())
        sourceMenu.addItem(withTitle: L("Play / Pause"), action: #selector(KasaneDocument.togglePlayback(_:)), keyEquivalent: " ")
        let flipItem = sourceMenu.addItem(withTitle: L("Flip Vertically"), action: #selector(KasaneDocument.toggleFlip(_:)), keyEquivalent: "f")
        flipItem.keyEquivalentModifierMask = [.command, .shift]
        let sourceItem = NSMenuItem()
        sourceItem.submenu = sourceMenu
        mainMenu.addItem(sourceItem)

        // Surface
        let surfaceMenu = NSMenu(title: L("Surface"))
        let addSurface = surfaceMenu.addItem(withTitle: L("Add Surface"), action: #selector(KasaneDocument.addSurface(_:)), keyEquivalent: "n")
        addSurface.keyEquivalentModifierMask = [.command, .shift]
        // サイドバーの「+」と同じ図形の一覧
        let shapeMenu = NSMenu(title: L("Add Shape"))
        for shape in KasaneDocument.SurfaceShapeChoice.allCases {
            let item = NSMenuItem(title: shape.title, action: #selector(KasaneDocument.addShapedSurface(_:)), keyEquivalent: "")
            item.representedObject = shape.rawValue
            shapeMenu.addItem(item)
            if shape == .hexagon { shapeMenu.addItem(.separator()) }
        }
        let shapeItem = NSMenuItem(title: L("Add Shape"), action: nil, keyEquivalent: "")
        shapeItem.submenu = shapeMenu
        surfaceMenu.addItem(shapeItem)
        surfaceMenu.addItem(withTitle: L("Delete Surface"), action: #selector(KasaneDocument.deleteSurface(_:)), keyEquivalent: "\u{8}")
        surfaceMenu.addItem(withTitle: L("Duplicate Surface"), action: #selector(KasaneDocument.duplicateSurface(_:)), keyEquivalent: "d")
        surfaceMenu.addItem(withTitle: L("Lock Surface"), action: #selector(KasaneDocument.toggleLock(_:)), keyEquivalent: "l")
        surfaceMenu.addItem(.separator())
        surfaceMenu.addItem(withTitle: L("Bring Forward"), action: #selector(KasaneDocument.bringSurfaceForward(_:)), keyEquivalent: "]")
        surfaceMenu.addItem(withTitle: L("Send Backward"), action: #selector(KasaneDocument.sendSurfaceBackward(_:)), keyEquivalent: "[")
        surfaceMenu.addItem(.separator())
        let assignItem = NSMenuItem(title: L("Assign to Output"), action: nil, keyEquivalent: "")
        assignItem.submenu = outputMenu.assignMenu
        surfaceMenu.addItem(assignItem)
        surfaceMenu.addItem(.separator())
        surfaceMenu.addItem(withTitle: L("Rotate 90° Left"), action: #selector(KasaneDocument.rotateLeft(_:)), keyEquivalent: "")
        surfaceMenu.addItem(withTitle: L("Rotate 90° Right"), action: #selector(KasaneDocument.rotateRight(_:)), keyEquivalent: "")
        surfaceMenu.addItem(withTitle: L("Reset Corners"), action: #selector(MappingCanvasView.resetQuad(_:)), keyEquivalent: "r")
        let resetCrop = surfaceMenu.addItem(withTitle: L("Reset Crop"), action: #selector(InputCanvasView.resetCrop(_:)), keyEquivalent: "r")
        resetCrop.keyEquivalentModifierMask = [.command, .shift]
        surfaceMenu.addItem(.separator())
        let blendMenu = NSMenu(title: L("Blend Mode"))
        for (mode, title) in [("normal", L("Normal")), ("add", L("Add")), ("multiply", L("Multiply")), ("screen", L("Screen"))] {
            let item = NSMenuItem(title: title, action: #selector(KasaneDocument.setBlendMode(_:)), keyEquivalent: "")
            item.representedObject = mode
            blendMenu.addItem(item)
        }
        let blendItem = NSMenuItem(title: L("Blend Mode"), action: nil, keyEquivalent: "")
        blendItem.submenu = blendMenu
        surfaceMenu.addItem(blendItem)
        surfaceMenu.addItem(.separator())
        surfaceMenu.addItem(withTitle: L("Convert to Curved Edges"), action: #selector(KasaneDocument.convertToCurvedEdges(_:)), keyEquivalent: "")
        surfaceMenu.addItem(withTitle: L("Convert to Mesh"), action: #selector(KasaneDocument.convertToMesh(_:)), keyEquivalent: "")
        surfaceMenu.addItem(withTitle: L("Convert to Quad"), action: #selector(KasaneDocument.convertToQuad(_:)), keyEquivalent: "")
        surfaceMenu.addItem(.separator())
        surfaceMenu.addItem(withTitle: L("Add Mask Surface"), action: #selector(KasaneDocument.addMaskSurface(_:)), keyEquivalent: "")
        let maskItem = surfaceMenu.addItem(withTitle: L("Edit Mask"), action: #selector(KasaneDocument.toggleMaskEditing(_:)), keyEquivalent: "m")
        maskItem.keyEquivalentModifierMask = [.command, .shift]
        let surfaceItem = NSMenuItem()
        surfaceItem.submenu = surfaceMenu
        mainMenu.addItem(surfaceItem)

        // Output (中身は OutputMenuController が接続中のディスプレイから作る)
        let outputItem = NSMenuItem()
        outputItem.submenu = outputMenu.menu
        mainMenu.addItem(outputItem)

        // View
        let viewMenu = NSMenu(title: L("View"))
        let sidebarItem = viewMenu.addItem(withTitle: L("Toggle Sidebar"), action: #selector(MainWindowController.toggleSidebarPanel(_:)), keyEquivalent: "s")
        sidebarItem.keyEquivalentModifierMask = [.command, .control]
        let inspectorItem = viewMenu.addItem(withTitle: L("Toggle Inspector"), action: #selector(MainWindowController.toggleInspectorPanel(_:)), keyEquivalent: "i")
        inspectorItem.keyEquivalentModifierMask = [.command, .control]
        let inputPaneItem = viewMenu.addItem(withTitle: L("Show Input Pane"), action: #selector(MainWindowController.toggleInputPane(_:)), keyEquivalent: "i")
        inputPaneItem.keyEquivalentModifierMask = [.command, .shift]
        let focusItem = viewMenu.addItem(withTitle: L("Focus Mode"), action: #selector(MainWindowController.toggleFocusMode(_:)), keyEquivalent: "h")
        focusItem.keyEquivalentModifierMask = [.command, .shift]
        viewMenu.addItem(.separator())
        viewMenu.addItem(withTitle: L("Zoom In"), action: #selector(MainWindowController.zoomIn(_:)), keyEquivalent: "=")
        viewMenu.addItem(withTitle: L("Zoom Out"), action: #selector(MainWindowController.zoomOut(_:)), keyEquivalent: "-")
        viewMenu.addItem(withTitle: L("Zoom to Fit"), action: #selector(MainWindowController.zoomToFit(_:)), keyEquivalent: "0")
        let xRayItem = viewMenu.addItem(withTitle: L("Outline Only (X-ray)"), action: #selector(MainWindowController.toggleXRay(_:)), keyEquivalent: "x")
        xRayItem.keyEquivalentModifierMask = [.command, .shift]
        // 参考画像: プロジェクターの位置から撮った写真を出力ペインの背景に敷く
        let referenceMenu = NSMenu(title: L("Reference Image"))
        referenceMenu.addItem(withTitle: L("Choose Image…"), action: #selector(KasaneDocument.chooseReferenceImage(_:)), keyEquivalent: "")
        referenceMenu.addItem(withTitle: L("Show Reference Image"), action: #selector(KasaneDocument.toggleReferenceImage(_:)), keyEquivalent: "")
        referenceMenu.addItem(.separator())
        for percent in [25, 50, 75, 100] {
            let item = NSMenuItem(title: String(format: L("Opacity %lld%%"), percent), action: #selector(KasaneDocument.setReferenceOpacity(_:)), keyEquivalent: "")
            item.representedObject = Double(percent) / 100
            referenceMenu.addItem(item)
        }
        referenceMenu.addItem(.separator())
        referenceMenu.addItem(withTitle: L("Remove Reference Image"), action: #selector(KasaneDocument.clearReferenceImage(_:)), keyEquivalent: "")
        let referenceItem = NSMenuItem(title: L("Reference Image"), action: nil, keyEquivalent: "")
        referenceItem.submenu = referenceMenu
        viewMenu.addItem(referenceItem)
        viewMenu.addItem(.separator())
        viewMenu.addItem(withTitle: L("Snap to Corners and Edges"), action: #selector(toggleSnapping(_:)), keyEquivalent: "")
        viewMenu.addItem(.separator())
        let editingItem = NSMenuItem(title: L("Editing Output"), action: nil, keyEquivalent: "")
        editingItem.submenu = outputMenu.editingMenu
        viewMenu.addItem(editingItem)
        let viewItem = NSMenuItem()
        viewItem.submenu = viewMenu
        mainMenu.addItem(viewItem)

        // Window
        let windowMenu = NSMenu(title: L("Window"))
        windowMenu.addItem(withTitle: L("Minimize"), action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: L("Zoom"), action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        windowMenu.addItem(.separator())
        let windowItem = NSMenuItem()
        windowItem.submenu = windowMenu
        mainMenu.addItem(windowItem)
        NSApp.windowsMenu = windowMenu

        // ヘルプ
        let helpMenu = NSMenu(title: L("Help"))
        // showHelp: は NSApplication の標準 (ヘルプブック) に取られるので、別名にして target も明示する
        let usageItem = helpMenu.addItem(withTitle: L("Kasane Mapper Help"), action: #selector(openUsageGuide(_:)), keyEquivalent: "?")
        usageItem.target = self
        let shortcutsItem = helpMenu.addItem(withTitle: L("Keyboard Shortcuts"), action: #selector(openShortcutList(_:)), keyEquivalent: "/")
        shortcutsItem.target = self
        let helpItem = NSMenuItem()
        helpItem.submenu = helpMenu
        mainMenu.addItem(helpItem)
        NSApp.helpMenu = helpMenu

        return mainMenu
    }

    /// 素材 > プリセット映像。同梱の .fs を「ジェネレーター / テストパターン / エフェクト」に分け、名前の順に並べる。
    /// 各項目に小さな見本の絵を付け、説明はツールチップに出す。先頭に、見本を並べたウィンドウを開く項目を置く。
    private static func makeShaderPresetMenu() -> NSMenu {
        let menu = NSMenu(title: L("Preset Visuals (ISF)"))
        let browse = menu.addItem(withTitle: L("Browse Preset Visuals…"), action: #selector(AppDelegate.showPresetBrowser(_:)), keyEquivalent: "p")
        browse.keyEquivalentModifierMask = [.command, .shift]
        menu.addItem(.separator())
        for group in ISFShader.PresetGroup.allCases {
            let presets = ShaderPresets.presets(in: group)
            guard !presets.isEmpty else { continue }
            let title = ShaderPresets.title(of: group)
            let submenu = NSMenu(title: title)
            for preset in presets {
                let item = NSMenuItem(title: preset.title, action: #selector(KasaneDocument.useShaderExample(_:)), keyEquivalent: "")
                item.representedObject = preset.file
                item.image = ShaderPresets.menuThumbnail(for: preset)
                item.toolTip = preset.description
                submenu.addItem(item)
            }
            let groupItem = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            groupItem.submenu = submenu
            menu.addItem(groupItem)
        }
        return menu
    }
}

extension AppDelegate: NSMenuItemValidation {
    /// Kasane Mapper について。ライセンスと同梱ライブラリの著作権表示 (THIRD-PARTY-NOTICES.txt) を添える。
    @objc func showAboutPanel(_ sender: Any?) {
        NSApp.orderFrontStandardAboutPanel(options: [.credits: Self.aboutCredits()])
    }

    /// 文字色は labelColor にする (Credits.rtf / .html を置くと黒の固定色になり、ダークモードで読めない)。
    private static func aboutCredits() -> NSAttributedString {
        let font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        let credits = NSMutableAttributedString(
            string: L("Kasane Mapper is free software, distributed under the GNU General Public License v3.0. The license is in the LICENSE file inside the app and on the disk image.") + "\n\n",
            attributes: [.font: font, .foregroundColor: NSColor.labelColor]
        )
        if let url = Bundle.main.url(forResource: "THIRD-PARTY-NOTICES", withExtension: "txt"),
           let notices = try? String(contentsOf: url, encoding: .utf8) {
            credits.append(NSAttributedString(
                string: reflowed(notices),
                attributes: [.font: font, .foregroundColor: NSColor.secondaryLabelColor]
            ))
        }
        return credits
    }

    /// 80 桁で折り返したライセンス文を、パネルの幅で折り返せるように段落ごとにつなぐ。
    /// 罫線の行は落とし、箇条書き (* や 1.) と見出し (: で終わる行) の改行は残す。
    private static func reflowed(_ text: String) -> String {
        var lines: [String] = []
        for raw in text.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if !line.isEmpty, line.allSatisfy({ $0 == "=" || $0 == "-" }) {
                if lines.last?.isEmpty == false { lines.append("") }
                continue
            }
            if line.isEmpty {
                if lines.last?.isEmpty == false { lines.append("") }
                continue
            }
            let startsItem = line.hasPrefix("*") || line.hasPrefix("- ") || line.first?.isNumber == true
            if let last = lines.last, !last.isEmpty, !last.hasSuffix(":"), !startsItem {
                lines[lines.count - 1] = last + " " + line
            } else {
                lines.append(line)
            }
        }
        return lines.joined(separator: "\n")
    }

    /// 表示 > 角と枠にスナップ。アプリ全体の設定 (UserDefaults)。
    @objc func toggleSnapping(_ sender: Any?) {
        MappingCanvasView.isSnappingEnabled.toggle()
    }

    /// 出力 > OSC を受け付ける。
    @objc func toggleOSC(_ sender: Any?) {
        RemoteHub.shared.isOSCEnabled.toggle()
        if let error = RemoteHub.shared.lastError {
            let alert = NSAlert()
            alert.messageText = L("OSC could not be started")
            alert.informativeText = error
            alert.runModal()
        }
    }

    /// 出力 > MIDI を受け付ける。
    @objc func toggleMIDI(_ sender: Any?) {
        RemoteHub.shared.isMIDIEnabled.toggle()
        if let error = RemoteHub.shared.lastError {
            let alert = NSAlert()
            alert.messageText = L("MIDI could not be started")
            alert.informativeText = error
            alert.runModal()
        }
    }

    /// 出力 > MIDI / OSC の割り当て…
    @objc func showRemoteMapping(_ sender: Any?) {
        RemoteMappingWindowController.shared.show()
    }

    /// 出力 > iPhone / iPad から操作。オンにして URL を案内する。
    @objc func toggleWebRemote(_ sender: Any?) {
        let hub = RemoteHub.shared
        if hub.isWebRemoteEnabled {
            hub.isWebRemoteEnabled = false
            return
        }
        hub.isWebRemoteEnabled = true
        let alert = NSAlert()
        if let error = hub.lastError {
            alert.messageText = L("Web remote could not be started")
            alert.informativeText = error
            hub.isWebRemoteEnabled = false
        } else {
            alert.messageText = L("Web Remote is on")
            let urls = hub.webRemoteURLs
            alert.informativeText = urls.isEmpty
                ? L("Connect this Mac to Wi-Fi or Ethernet, then open the address shown here on the iPhone or iPad.")
                : String(format: L("On an iPhone or iPad on the same Wi-Fi, open:\n%@\n\nScenes, blackout, the alignment pattern, play / pause and brightness can be controlled from there, and the corners can be nudged while standing at the wall. Turn it off from the same menu when done."), urls.joined(separator: "\n"))
        }
        alert.runModal()
    }

    /// ファイル > テンプレートから新規。
    @objc func newDocumentFromTemplate(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String, let template = KasaneDocument.Template(rawValue: key) else { return }
        do {
            let document = try NSDocumentController.shared.openUntitledDocumentAndDisplay(true)
            (document as? KasaneDocument)?.apply(template: template)
        } catch {
            NSApp.presentError(error)
        }
    }

    /// 素材 > プリセット映像 > 一覧から選ぶ…
    @objc func showPresetBrowser(_ sender: Any?) {
        PresetBrowserWindowController.shared.show()
    }

    @objc func openUsageGuide(_ sender: Any?) {
        HelpWindowController.shared.show()
    }

    @objc func openShortcutList(_ sender: Any?) {
        HelpWindowController.shared.show(scrollingTo: L("Keyboard Shortcuts"))
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(toggleSnapping(_:)) {
            item.state = MappingCanvasView.isSnappingEnabled ? .on : .off
        }
        return true
    }
}

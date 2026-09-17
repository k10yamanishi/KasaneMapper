import AppKit
import Metal
import UniformTypeIdentifiers
import Syphon

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    private var state: MappingState!
    private var renderer: QuadRenderer!
    private var testPatternSource: TestPatternSource!
    private var outputManager: OutputManager!
    private var syphonMenu: SyphonMenuController!
    private var mainWindowController: MainWindowController?

    /// 起動完了前に Finder などから渡されたファイル。
    private var pendingURLs: [URL] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let device = MTLCreateSystemDefaultDevice() else {
            fatalError("Metal is not supported on this machine")
        }
        do {
            renderer = try QuadRenderer(device: device, pixelFormat: .bgra8Unorm)
            testPatternSource = try TestPatternSource(device: device)
        } catch {
            fatalError("Failed to set up Metal: \(error)")
        }
        state = MappingState(initialSource: testPatternSource)
        outputManager = OutputManager(state: state, renderer: renderer)
        syphonMenu = SyphonMenuController(
            device: device,
            currentServerUUID: { [weak self] in
                (self?.state.source as? SyphonSource).flatMap { SyphonSource.uuid(of: $0.serverDescription) }
            },
            onSelectServer: { [weak self] description in
                self?.connectSyphon(serverDescription: description)
            }
        )

        NSApp.setActivationPolicy(.regular)
        NSApp.mainMenu = makeMainMenu()

        let controller = MainWindowController(state: state, renderer: renderer) { [weak self] url in
            self?.loadVideo(url: url)
        }
        controller.showWindow(nil)
        mainWindowController = controller

        NSApp.activate(ignoringOtherApps: true)

        if let url = pendingURLs.last {
            pendingURLs.removeAll()
            loadVideo(url: url)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationWillTerminate(_ notification: Notification) {
        outputManager?.closeAll()
        syphonMenu?.stopTestServer()
        state?.source.stop()
    }

    /// Finder の「このアプリケーションで開く」や `open -a` から。
    func application(_ application: NSApplication, open urls: [URL]) {
        guard state != nil else {
            pendingURLs.append(contentsOf: urls)
            return
        }
        if let url = urls.last {
            loadVideo(url: url)
        }
    }

    // MARK: - Sources

    func loadVideo(url: URL) {
        do {
            state.source = try VideoSource(url: url, device: renderer.device)
        } catch {
            let alert = NSAlert()
            alert.messageText = "動画を開けませんでした"
            alert.informativeText = error.localizedDescription
            alert.alertStyle = .warning
            alert.runModal()
        }
    }

    func connectSyphon(serverDescription: [String: Any]) {
        guard let source = SyphonSource(serverDescription: serverDescription, device: renderer.device) else {
            let alert = NSAlert()
            alert.messageText = "Syphon サーバーに接続できませんでした"
            alert.informativeText = SyphonSource.displayName(for: serverDescription)
            alert.alertStyle = .warning
            alert.runModal()
            return
        }
        state.source = source
    }

    // MARK: - Actions

    @objc func openVideo(_ sender: Any?) {
        let panel = NSOpenPanel()
        panel.title = "動画を開く"
        panel.allowedContentTypes = [.movie]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            loadVideo(url: url)
        }
    }

    @objc func useTestPattern(_ sender: Any?) {
        state.source = testPatternSource
    }

    @objc func togglePlayback(_ sender: Any?) {
        state.togglePlayback()
    }

    @objc func toggleFlip(_ sender: Any?) {
        state.toggleFlip()
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(toggleFlip(_:)) {
            menuItem.state = state.flipVertically ? .on : .off
        }
        return true
    }

    /// メニューの「Close All Outputs」とキャンバスの Esc から呼ばれる。
    @objc func closeAllOutputs(_ sender: Any?) {
        outputManager.closeAll()
    }

    // MARK: - Menu

    private func makeMainMenu() -> NSMenu {
        let mainMenu = NSMenu()

        // App
        let appMenu = NSMenu()
        appMenu.addItem(
            withTitle: "About Kasane Mapper",
            action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
            keyEquivalent: ""
        )
        appMenu.addItem(.separator())
        appMenu.addItem(
            withTitle: "Hide Kasane Mapper",
            action: #selector(NSApplication.hide(_:)),
            keyEquivalent: "h"
        )
        appMenu.addItem(.separator())
        appMenu.addItem(
            withTitle: "Quit Kasane Mapper",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        let appItem = NSMenuItem()
        appItem.submenu = appMenu
        mainMenu.addItem(appItem)

        // File
        let fileMenu = NSMenu(title: "File")
        fileMenu.addItem(
            withTitle: "Open Video…",
            action: #selector(openVideo(_:)),
            keyEquivalent: "o"
        )
        let fileItem = NSMenuItem()
        fileItem.submenu = fileMenu
        mainMenu.addItem(fileItem)

        // Edit (テキスト入力のコピー & ペーストを効かせるために必要)
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let editItem = NSMenuItem()
        editItem.submenu = editMenu
        mainMenu.addItem(editItem)

        // Source
        let sourceMenu = NSMenu(title: "Source")
        sourceMenu.addItem(
            withTitle: "Test Pattern",
            action: #selector(useTestPattern(_:)),
            keyEquivalent: "t"
        )
        let syphonItem = NSMenuItem(title: "Syphon", action: nil, keyEquivalent: "")
        syphonItem.submenu = syphonMenu.menu
        sourceMenu.addItem(syphonItem)
        sourceMenu.addItem(.separator())
        sourceMenu.addItem(
            withTitle: "Play / Pause",
            action: #selector(togglePlayback(_:)),
            keyEquivalent: " "
        )
        let flipItem = NSMenuItem(
            title: "Flip Vertically",
            action: #selector(toggleFlip(_:)),
            keyEquivalent: "f"
        )
        flipItem.keyEquivalentModifierMask = [.command, .shift]
        sourceMenu.addItem(flipItem)
        let sourceItem = NSMenuItem()
        sourceItem.submenu = sourceMenu
        mainMenu.addItem(sourceItem)

        // Surface
        let surfaceMenu = NSMenu(title: "Surface")
        surfaceMenu.addItem(
            withTitle: "Reset Corners",
            action: #selector(MappingCanvasView.resetQuad(_:)),
            keyEquivalent: "r"
        )
        let surfaceItem = NSMenuItem()
        surfaceItem.submenu = surfaceMenu
        mainMenu.addItem(surfaceItem)

        // Output (中身は OutputManager が接続中のディスプレイから作る)
        let outputItem = NSMenuItem()
        outputItem.submenu = outputManager.menu
        mainMenu.addItem(outputItem)

        // Window
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(
            withTitle: "Minimize",
            action: #selector(NSWindow.performMiniaturize(_:)),
            keyEquivalent: "m"
        )
        windowMenu.addItem(
            withTitle: "Zoom",
            action: #selector(NSWindow.performZoom(_:)),
            keyEquivalent: ""
        )
        let windowItem = NSMenuItem()
        windowItem.submenu = windowMenu
        mainMenu.addItem(windowItem)
        NSApp.windowsMenu = windowMenu

        return mainMenu
    }
}

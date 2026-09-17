import AppKit
import UniformTypeIdentifiers

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var outputMenu: OutputMenuController!
    private var syphonMenu: SyphonMenuController!

    private var currentDocument: KasaneDocument? {
        NSDocumentController.shared.currentDocument as? KasaneDocument
    }

    func applicationWillFinishLaunching(_ notification: Notification) {
        do {
            AppServices.shared = try AppServices()
        } catch {
            fatalError("Failed to set up Metal: \(error)")
        }

        outputMenu = OutputMenuController { [weak self] in
            self?.currentDocument?.outputManager
        }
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

        NSApp.mainMenu = makeMainMenu()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationWillTerminate(_ notification: Notification) {
        syphonMenu?.stopTestServer()
    }

    /// Finder の「このアプリケーションで開く」や `open -a` から。
    /// `.kasane` は書類として開き、動画は最前面の書類に読み込む。
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            if url.pathExtension.lowercased() == "kasane" {
                NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { _, _, error in
                    if let error {
                        NSApp.presentError(error)
                    }
                }
            } else if let type = UTType(filenameExtension: url.pathExtension), type.conforms(to: .movie) {
                openMovie(url)
            }
        }
    }

    private func openMovie(_ url: URL) {
        if let document = currentDocument {
            document.loadVideo(url: url)
            return
        }
        do {
            let document = try NSDocumentController.shared.openUntitledDocumentAndDisplay(true)
            (document as? KasaneDocument)?.loadVideo(url: url)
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
        fileMenu.addItem(withTitle: "New", action: #selector(NSDocumentController.newDocument(_:)), keyEquivalent: "n")
        fileMenu.addItem(withTitle: "Open…", action: #selector(NSDocumentController.openDocument(_:)), keyEquivalent: "o")

        // AppKit が「Clear Menu」を持つサブメニューを最近使った書類で埋める
        let recentMenu = NSMenu(title: "Open Recent")
        recentMenu.addItem(
            withTitle: "Clear Menu",
            action: #selector(NSDocumentController.clearRecentDocuments(_:)),
            keyEquivalent: ""
        )
        let recentItem = NSMenuItem(title: "Open Recent", action: nil, keyEquivalent: "")
        recentItem.submenu = recentMenu
        fileMenu.addItem(recentItem)

        fileMenu.addItem(.separator())
        fileMenu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        fileMenu.addItem(withTitle: "Save", action: #selector(NSDocument.save(_:)), keyEquivalent: "s")
        let saveAs = fileMenu.addItem(withTitle: "Save As…", action: #selector(NSDocument.saveAs(_:)), keyEquivalent: "S")
        saveAs.keyEquivalentModifierMask = [.command, .shift]
        fileMenu.addItem(withTitle: "Revert to Saved", action: #selector(NSDocument.revertToSaved(_:)), keyEquivalent: "")
        fileMenu.addItem(.separator())
        fileMenu.addItem(withTitle: "Import Video…", action: #selector(KasaneDocument.importVideo(_:)), keyEquivalent: "i")
        let fileItem = NSMenuItem()
        fileItem.submenu = fileMenu
        mainMenu.addItem(fileItem)

        // Edit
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
        sourceMenu.addItem(withTitle: "Test Pattern", action: #selector(KasaneDocument.useTestPattern(_:)), keyEquivalent: "t")
        let syphonItem = NSMenuItem(title: "Syphon", action: nil, keyEquivalent: "")
        syphonItem.submenu = syphonMenu.menu
        sourceMenu.addItem(syphonItem)
        sourceMenu.addItem(.separator())
        sourceMenu.addItem(withTitle: "Play / Pause", action: #selector(KasaneDocument.togglePlayback(_:)), keyEquivalent: " ")
        let flipItem = sourceMenu.addItem(withTitle: "Flip Vertically", action: #selector(KasaneDocument.toggleFlip(_:)), keyEquivalent: "f")
        flipItem.keyEquivalentModifierMask = [.command, .shift]
        let sourceItem = NSMenuItem()
        sourceItem.submenu = sourceMenu
        mainMenu.addItem(sourceItem)

        // Surface
        let surfaceMenu = NSMenu(title: "Surface")
        let addSurface = surfaceMenu.addItem(withTitle: "Add Surface", action: #selector(KasaneDocument.addSurface(_:)), keyEquivalent: "n")
        addSurface.keyEquivalentModifierMask = [.command, .shift]
        surfaceMenu.addItem(withTitle: "Delete Surface", action: #selector(KasaneDocument.deleteSurface(_:)), keyEquivalent: "\u{8}")
        surfaceMenu.addItem(.separator())
        surfaceMenu.addItem(withTitle: "Bring Forward", action: #selector(KasaneDocument.bringSurfaceForward(_:)), keyEquivalent: "]")
        surfaceMenu.addItem(withTitle: "Send Backward", action: #selector(KasaneDocument.sendSurfaceBackward(_:)), keyEquivalent: "[")
        surfaceMenu.addItem(.separator())
        surfaceMenu.addItem(withTitle: "Reset Corners", action: #selector(MappingCanvasView.resetQuad(_:)), keyEquivalent: "r")
        let resetCrop = surfaceMenu.addItem(withTitle: "Reset Crop", action: #selector(InputCanvasView.resetCrop(_:)), keyEquivalent: "r")
        resetCrop.keyEquivalentModifierMask = [.command, .shift]
        let surfaceItem = NSMenuItem()
        surfaceItem.submenu = surfaceMenu
        mainMenu.addItem(surfaceItem)

        // Output (中身は OutputMenuController が接続中のディスプレイから作る)
        let outputItem = NSMenuItem()
        outputItem.submenu = outputMenu.menu
        mainMenu.addItem(outputItem)

        // View
        let viewMenu = NSMenu(title: "View")
        let sidebarItem = viewMenu.addItem(withTitle: "Toggle Sidebar", action: #selector(NSSplitViewController.toggleSidebar(_:)), keyEquivalent: "s")
        sidebarItem.keyEquivalentModifierMask = [.command, .control]
        let inspectorItem = viewMenu.addItem(withTitle: "Toggle Inspector", action: #selector(NSSplitViewController.toggleInspector(_:)), keyEquivalent: "i")
        inspectorItem.keyEquivalentModifierMask = [.command, .control]
        let viewItem = NSMenuItem()
        viewItem.submenu = viewMenu
        mainMenu.addItem(viewItem)

        // Window
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        windowMenu.addItem(.separator())
        let windowItem = NSMenuItem()
        windowItem.submenu = windowMenu
        mainMenu.addItem(windowItem)
        NSApp.windowsMenu = windowMenu

        return mainMenu
    }
}

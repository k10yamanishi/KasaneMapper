import AppKit
import Metal

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let state = MappingState()
    private var renderer: QuadRenderer!
    private var outputManager: OutputManager!
    private var mainWindowController: MainWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let device = MTLCreateSystemDefaultDevice() else {
            fatalError("Metal is not supported on this machine")
        }
        do {
            renderer = try QuadRenderer(device: device, pixelFormat: .bgra8Unorm)
        } catch {
            fatalError("Failed to create renderer: \(error)")
        }
        outputManager = OutputManager(state: state, renderer: renderer)

        NSApp.setActivationPolicy(.regular)
        NSApp.mainMenu = makeMainMenu()

        let controller = MainWindowController(state: state, renderer: renderer)
        controller.showWindow(nil)
        mainWindowController = controller

        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationWillTerminate(_ notification: Notification) {
        outputManager?.closeAll()
    }

    // MARK: - Actions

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

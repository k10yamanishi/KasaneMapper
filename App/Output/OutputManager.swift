import AppKit
import KasaneCore

/// 出力ウィンドウの生成と破棄、ディスプレイ構成の変化への追従、Output メニューの中身を担当する。
@MainActor
final class OutputManager: NSObject, NSMenuDelegate {
    private let state: MappingState
    private let renderer: QuadRenderer
    private var controllers: [CGDirectDisplayID: OutputWindowController] = [:]

    /// メニューバーの「Output」メニュー。開くたびに現在のディスプレイ一覧で作り直す。
    let menu = NSMenu(title: "Output")

    init(state: MappingState, renderer: QuadRenderer) {
        self.state = state
        self.renderer = renderer
        super.init()

        menu.delegate = self
        rebuildMenu()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screensDidChange(_:)),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
    }

    // MARK: - Outputs

    var activeDisplayIDs: Set<CGDirectDisplayID> {
        Set(controllers.keys)
    }

    func isActive(_ display: DisplayInfo) -> Bool {
        controllers[display.id] != nil
    }

    func toggle(_ display: DisplayInfo) {
        if isActive(display) {
            close(display.id)
        } else {
            open(display)
        }
    }

    func open(_ display: DisplayInfo) {
        guard controllers[display.id] == nil, let screen = display.screen else { return }
        let controller = OutputWindowController(
            display: display,
            screen: screen,
            state: state,
            renderer: renderer
        )
        controllers[display.id] = controller
        controller.present()
    }

    func close(_ displayID: CGDirectDisplayID) {
        guard let controller = controllers.removeValue(forKey: displayID) else { return }
        controller.close()
    }

    func closeAll() {
        for id in Array(controllers.keys) {
            close(id)
        }
    }

    // MARK: - Display changes

    @objc private func screensDidChange(_ notification: Notification) {
        let connected = Dictionary(uniqueKeysWithValues: DisplayInfo.connected().map { ($0.id, $0) })
        for (id, controller) in controllers {
            if let display = connected[id], let screen = display.screen {
                controller.fit(to: screen)
            } else {
                // 抜かれたディスプレイの出力は閉じる。再接続時の自動復帰は Phase 1 で扱う。
                close(id)
            }
        }
        rebuildMenu()
    }

    // MARK: - Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        rebuildMenu()
    }

    private func rebuildMenu() {
        menu.removeAllItems()

        let displays = DisplayInfo.connected()
        if displays.isEmpty {
            let item = NSMenuItem(title: "No Displays", action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
        }

        for (index, display) in displays.enumerated() {
            let item = NSMenuItem(
                title: display.menuTitle,
                action: #selector(toggleDisplayItem(_:)),
                keyEquivalent: index < 9 ? String(index + 1) : ""
            )
            item.keyEquivalentModifierMask = [.command, .option]
            item.target = self
            item.representedObject = display
            item.state = isActive(display) ? .on : .off
            menu.addItem(item)
        }

        menu.addItem(.separator())

        let closeItem = NSMenuItem(
            title: "Close All Outputs",
            action: #selector(AppDelegate.closeAllOutputs(_:)),
            keyEquivalent: "w"
        )
        closeItem.keyEquivalentModifierMask = [.command, .shift]
        menu.addItem(closeItem)
    }

    @objc private func toggleDisplayItem(_ sender: NSMenuItem) {
        guard let display = sender.representedObject as? DisplayInfo else { return }
        toggle(display)
    }
}

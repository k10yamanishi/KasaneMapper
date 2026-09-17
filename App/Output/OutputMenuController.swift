import AppKit

/// メニューバーの「Output」メニュー。接続中のディスプレイを列挙し、最前面の書類の出力を切り替える。
@MainActor
final class OutputMenuController: NSObject, NSMenuDelegate {
    let menu = NSMenu(title: L("Output"))

    private let currentManager: @MainActor () -> OutputManager?

    init(currentManager: @escaping @MainActor () -> OutputManager?) {
        self.currentManager = currentManager
        super.init()
        menu.delegate = self
        menu.autoenablesItems = false
        rebuild()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screensDidChange(_:)),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        rebuild()
    }

    @objc private func screensDidChange(_ notification: Notification) {
        rebuild()
    }

    private func rebuild() {
        menu.removeAllItems()
        let manager = currentManager()

        let displays = DisplayInfo.connected()
        if displays.isEmpty {
            let item = NSMenuItem(title: L("No Displays"), action: nil, keyEquivalent: "")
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
            item.isEnabled = manager != nil
            item.state = (manager?.isDesired(display) ?? false) ? .on : .off
            menu.addItem(item)
        }

        menu.addItem(.separator())

        let closeItem = NSMenuItem(
            title: L("Close All Outputs"),
            action: #selector(KasaneDocument.closeAllOutputs(_:)),
            keyEquivalent: "w"
        )
        closeItem.keyEquivalentModifierMask = [.command, .shift]
        closeItem.isEnabled = manager?.hasOutputs ?? false
        menu.addItem(closeItem)
    }

    @objc private func toggleDisplayItem(_ sender: NSMenuItem) {
        guard let display = sender.representedObject as? DisplayInfo else { return }
        currentManager()?.toggle(display)
    }
}

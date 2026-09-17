import AppKit
import Metal
import Syphon

/// Source > Syphon サブメニュー。開くたびに接続可能なサーバーを列挙する。
@MainActor
final class SyphonMenuController: NSObject, NSMenuDelegate {
    let menu = NSMenu(title: L("Syphon"))

    private let device: MTLDevice
    private let onSelectServer: @MainActor ([String: Any]) -> Void
    private let currentServerUUID: @MainActor () -> String?
    private var testServer: SyphonTestServer?

    init(
        device: MTLDevice,
        currentServerUUID: @escaping @MainActor () -> String?,
        onSelectServer: @escaping @MainActor ([String: Any]) -> Void
    ) {
        self.device = device
        self.currentServerUUID = currentServerUUID
        self.onSelectServer = onSelectServer
        super.init()
        menu.delegate = self
        rebuild()
    }

    var isTestServerRunning: Bool { testServer != nil }

    func stopTestServer() {
        testServer?.stop()
        testServer = nil
    }

    // MARK: - NSMenuDelegate

    func menuNeedsUpdate(_ menu: NSMenu) {
        rebuild()
    }

    private func rebuild() {
        menu.removeAllItems()

        let servers = SyphonServerDirectory.shared().servers
        if servers.isEmpty {
            let item = NSMenuItem(title: L("No Syphon Servers"), action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
        }

        let current = currentServerUUID()
        for description in servers {
            let dictionary: [String: Any] = description
            let item = NSMenuItem(
                title: SyphonSource.displayName(for: dictionary),
                action: #selector(selectServer(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = dictionary
            if let uuid = SyphonSource.uuid(of: dictionary), uuid == current {
                item.state = .on
            }
            if let icon = dictionary[SyphonServerDescriptionIconKey] as? NSImage {
                let small = icon.copy() as! NSImage
                small.size = NSSize(width: 16, height: 16)
                item.image = small
            }
            menu.addItem(item)
        }

        menu.addItem(.separator())

        let testItem = NSMenuItem(
            title: L("Publish Test Pattern Server"),
            action: #selector(toggleTestServer(_:)),
            keyEquivalent: ""
        )
        testItem.target = self
        testItem.state = isTestServerRunning ? .on : .off
        menu.addItem(testItem)
    }

    @objc private func selectServer(_ sender: NSMenuItem) {
        guard let description = sender.representedObject as? [String: Any] else { return }
        onSelectServer(description)
    }

    @objc private func toggleTestServer(_ sender: Any?) {
        if isTestServerRunning {
            stopTestServer()
        } else {
            testServer = SyphonTestServer(device: device)
        }
    }
}

import AppKit
import AVFoundation

/// 素材 > カメラ サブメニュー。開くたびに接続中のカメラを列挙する。
@MainActor
final class CameraMenuController: NSObject, NSMenuDelegate {
    let menu = NSMenu(title: L("Camera"))
    private let onSelect: @MainActor (AVCaptureDevice) -> Void

    init(onSelect: @escaping @MainActor (AVCaptureDevice) -> Void) {
        self.onSelect = onSelect
        super.init()
        menu.delegate = self
        rebuild()
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        rebuild()
    }

    private func rebuild() {
        menu.removeAllItems()
        let devices = CameraSource.availableDevices
        if devices.isEmpty {
            let item = NSMenuItem(title: L("No Cameras"), action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
        }
        for device in devices {
            let item = NSMenuItem(title: device.localizedName, action: #selector(selectDevice(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = device.uniqueID
            menu.addItem(item)
        }
    }

    @objc private func selectDevice(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String,
              let device = CameraSource.availableDevices.first(where: { $0.uniqueID == id })
        else { return }
        onSelect(device)
    }
}

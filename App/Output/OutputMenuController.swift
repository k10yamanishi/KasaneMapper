import AppKit

/// メニューバーの「Output」メニュー。接続中のディスプレイを列挙し、最前面の書類の出力を切り替える。
@MainActor
final class OutputMenuController: NSObject, NSMenuDelegate {
    let menu = NSMenu(title: L("Output"))
    /// 表示 > 編集する出力。OUTPUT ペインのポップアップと同じ内容。
    let editingMenu = NSMenu(title: L("Editing Output"))
    /// サーフェス > 出力に割り当て。選択中のサーフェスの出力先。
    let assignMenu = NSMenu(title: L("Assign to Output"))
    private let currentState: @MainActor () -> MappingState?

    private let currentManager: @MainActor () -> OutputManager?

    init(currentManager: @escaping @MainActor () -> OutputManager?, currentState: @escaping @MainActor () -> MappingState?) {
        self.currentManager = currentManager
        self.currentState = currentState
        super.init()
        menu.delegate = self
        menu.autoenablesItems = false
        editingMenu.delegate = self
        editingMenu.autoenablesItems = false
        assignMenu.delegate = self
        assignMenu.autoenablesItems = false
        rebuild()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screensDidChange(_:)),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        if menu === editingMenu {
            rebuildEditingMenu()
        } else if menu === assignMenu {
            rebuildAssignMenu()
        } else {
            rebuild()
        }
    }

    /// 「すべての出力」+ 登録済みの出力 + 未登録の接続中ディスプレイを並べる。
    private func fillOutputItems(in menu: NSMenu, selectedKey: String, action: Selector) {
        menu.removeAllItems()
        guard let manager = currentManager() else {
            let item = NSMenuItem(title: L("All Outputs"), action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
            return
        }
        for choice in manager.choices() {
            let item = NSMenuItem(title: choice.title, action: action, keyEquivalent: "")
            item.target = self
            item.representedObject = choice.key
            item.state = choice.key == selectedKey ? .on : .off
            menu.addItem(item)
        }
    }

    private func rebuildEditingMenu() {
        let key = currentManager()?.choiceKey(for: currentState()?.editingOutputID) ?? "all"
        fillOutputItems(in: editingMenu, selectedKey: key, action: #selector(selectEditingOutput(_:)))
    }

    private func rebuildAssignMenu() {
        let state = currentState()
        let key = currentManager()?.choiceKey(for: state?.selectedSurface?.outputID) ?? "all"
        fillOutputItems(in: assignMenu, selectedKey: key, action: #selector(assignOutput(_:)))
        for item in assignMenu.items {
            item.isEnabled = state?.selectedSurface != nil
        }
    }

    @objc private func selectEditingOutput(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String, let manager = currentManager() else { return }
        currentState()?.editingOutputID = manager.outputID(forChoiceKey: key)
    }

    @objc private func assignOutput(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String, let manager = currentManager() else { return }
        let id = manager.outputID(forChoiceKey: key)
        currentState()?.updateSelectedSurface(actionName: L("Assign Output")) { $0.outputID = id }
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
            item.state = (manager?.isEnabled(display) ?? false) ? .on : .off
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

        menu.addItem(.separator())
        let state = currentState()
        let blackoutItem = NSMenuItem(title: L("Blackout"), action: #selector(KasaneDocument.toggleBlackout(_:)), keyEquivalent: "b")
        blackoutItem.keyEquivalentModifierMask = [.command, .shift]
        blackoutItem.isEnabled = state != nil
        blackoutItem.state = (state?.isBlackedOut ?? false) ? .on : .off
        menu.addItem(blackoutItem)
        let patternItem = NSMenuItem(title: L("Show Alignment Pattern"), action: #selector(KasaneDocument.toggleAlignmentPattern(_:)), keyEquivalent: "t")
        patternItem.keyEquivalentModifierMask = [.command, .shift]
        patternItem.isEnabled = state != nil
        patternItem.state = (state?.showsAlignmentPattern ?? false) ? .on : .off
        menu.addItem(patternItem)
        let controlsItem = NSMenuItem(title: L("Show Controls in Output"), action: #selector(KasaneDocument.toggleControlsInOutput(_:)), keyEquivalent: "d")
        controlsItem.keyEquivalentModifierMask = [.command, .shift]
        controlsItem.isEnabled = state != nil
        controlsItem.state = (state?.showsControlsInOutput ?? false) ? .on : .off
        menu.addItem(controlsItem)
        menu.addItem(.separator())
        let arrangeItem = NSMenuItem(title: L("Arrange Projectors Side by Side…"), action: #selector(KasaneDocument.arrangeProjectors(_:)), keyEquivalent: "")
        arrangeItem.isEnabled = state != nil
        menu.addItem(arrangeItem)
        let calibrateItem = NSMenuItem(title: L("Calibrate Corners with Camera…"), action: #selector(KasaneDocument.showCameraCalibration(_:)), keyEquivalent: "")
        calibrateItem.isEnabled = state != nil
        menu.addItem(calibrateItem)

        menu.addItem(.separator())
        let syphonItem = NSMenuItem(title: L("Publish Outputs via Syphon"), action: #selector(KasaneDocument.toggleSyphonOutput(_:)), keyEquivalent: "")
        syphonItem.isEnabled = manager != nil
        syphonItem.state = (manager?.publishesSyphon ?? false) ? .on : .off
        menu.addItem(syphonItem)

        // リモート操作
        menu.addItem(.separator())
        let oscItem = NSMenuItem(title: String(format: L("Accept OSC (port %lld)"), Int(RemoteHub.oscPort)), action: #selector(AppDelegate.toggleOSC(_:)), keyEquivalent: "")
        oscItem.state = RemoteHub.shared.isOSCEnabled ? .on : .off
        menu.addItem(oscItem)
        let midiItem = NSMenuItem(title: L("Accept MIDI"), action: #selector(AppDelegate.toggleMIDI(_:)), keyEquivalent: "")
        midiItem.state = RemoteHub.shared.isMIDIEnabled ? .on : .off
        menu.addItem(midiItem)
        let webItem = NSMenuItem(title: L("Control from iPhone / iPad (Web Remote)…"), action: #selector(AppDelegate.toggleWebRemote(_:)), keyEquivalent: "")
        webItem.state = RemoteHub.shared.isWebRemoteEnabled ? .on : .off
        menu.addItem(webItem)
    }

    /// OUTPUT ペインのボタンからも同じ経路で切り替える (編集ウィンドウの退避を含む)。
    @objc func toggleDisplay(_ sender: NSMenuItem) {
        toggleDisplayItem(sender)
    }

    @objc private func toggleDisplayItem(_ sender: NSMenuItem) {
        guard let display = sender.representedObject as? DisplayInfo, let manager = currentManager() else { return }

        // 開く操作で、編集ウィンドウがそのディスプレイに載っているなら、隠れないように退避させる
        if !manager.isEnabled(display), let window = NSApp.mainWindow, let windowDisplay = window.screen.flatMap(DisplayInfo.init(screen:)),
           windowDisplay.id == display.id {
            let others = DisplayInfo.connected().filter { $0.id != display.id }
            if let other = others.first, let screen = other.screen {
                Self.move(window, to: screen)
            } else {
                let alert = NSAlert()
                alert.messageText = L("The output will cover the editor window")
                alert.informativeText = L("This Mac has only one display. Press Esc to close the output and get the editor back.")
                alert.addButton(withTitle: L("Open Output"))
                alert.addButton(withTitle: L("Cancel"))
                guard alert.runModal() == .alertFirstButtonReturn else { return }
            }
        }
        manager.toggle(display)
    }

    /// ウィンドウを別のディスプレイの中央へ移す。
    private static func move(_ window: NSWindow, to screen: NSScreen) {
        let visible = screen.visibleFrame
        var frame = window.frame
        frame.size.width = min(frame.width, visible.width)
        frame.size.height = min(frame.height, visible.height)
        frame.origin.x = visible.midX - frame.width / 2
        frame.origin.y = visible.midY - frame.height / 2
        window.setFrame(frame, display: true, animate: false)
    }
}

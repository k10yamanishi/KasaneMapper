#if DEBUG
import AppKit

/// 開発用: 外から送った短いスクリプトで、書類ウィンドウにマウスとキーの操作を流し込む (Release には入らない)。
///
/// アプリを前面に出さずに、ドラッグを含む操作を自動で確かめるためのもの。`scripts/inject-events.swift` から送る。
/// 座標はウィンドウの左上を原点とするポイント (ウィンドウのスクリーンショットの座標と同じ)。
///
///     down x y [shift|cmd|alt]     ボタンを押す
///     drag x y                     押したまま動かす
///     up x y                       離す
///     click x y [回数]              クリック (2 でダブルクリック)
///     move x y                     カーソルを動かす (押さない)
///     key 文字 [shift|cmd|alt]      キーを押す (return / escape / tab / delete / left / right / up / down も可)
///     scroll x y 量                 カーソルの下をスクロールする (正で下へ、ピクセル)
///     dump [パス]                   ビューの位置と safe area を書き出す
///     hit x y [パス]                その位置でクリックを受ける部品の名前を書き足す
///     dropsource 番号 x y           素材の一覧の その番号の素材を、その位置に落としたことにする
///     menu 名前/名前                メニューの項目を押す (例: menu 素材/未使用の素材をすべて外す)
///     target 題名の一部             以降の操作を、題名にその文字を含むウィンドウ (パネルなど) に送る。引数なしで書類のウィンドウへ戻す
///     wait 秒
///
/// 命令は ";" で区切る。例: `down 665 208; drag 700 220; drag 760 245; up 760 245`
@MainActor
enum DebugEventInjector {
    static let notificationName = Notification.Name("com.kasanemapper.debug.inject")

    static func install() {
        DistributedNotificationCenter.default().addObserver(forName: notificationName, object: nil, queue: .main) { notification in
            guard let script = notification.object as? String else { return }
            MainActor.assumeIsolated { run(script) }
        }
    }

    private static func run(_ script: String) {
        // 一番手前の書類ウィンドウ
        guard let documentWindow = NSApp.orderedWindows.first(where: { $0.windowController is MainWindowController && $0.isVisible }) else { return }
        let commands = script.split(separator: ";").map { $0.split(separator: " ").map(String.init) }
        var window = documentWindow
        var height = window.frame.height
        Task { @MainActor in
            var flags: NSEvent.ModifierFlags = []
            for parts in commands where !parts.isEmpty {
                func point(_ i: Int) -> NSPoint {
                    let x = Double(parts[i]) ?? 0, y = Double(parts[i + 1]) ?? 0
                    return NSPoint(x: x, y: height - y)
                }
                func modifiers(_ i: Int) -> NSEvent.ModifierFlags {
                    guard parts.count > i else { return [] }
                    switch parts[i] {
                    case "shift": return .shift
                    case "cmd": return .command
                    case "alt": return .option
                    default: return []
                    }
                }
                switch parts[0] {
                case "down":
                    flags = modifiers(3)
                    send(.leftMouseDown, at: point(1), flags: flags, in: window)
                case "drag":
                    send(.leftMouseDragged, at: point(1), flags: flags, in: window)
                case "up":
                    send(.leftMouseUp, at: point(1), flags: flags, in: window)
                    flags = []
                case "move":
                    send(.mouseMoved, at: point(1), flags: [], in: window)
                case "click":
                    let count = parts.count > 3 ? Int(parts[3]) ?? 1 : 1
                    for n in 1...max(count, 1) {
                        send(.leftMouseDown, at: point(1), flags: [], in: window, clickCount: n)
                        send(.leftMouseUp, at: point(1), flags: [], in: window, clickCount: n)
                    }
                case "key":
                    guard parts.count > 1 else { continue }
                    sendKey(parts[1], flags: modifiers(2), in: window)
                case "scroll":
                    // scroll x y 量 (正で下へ)。カーソルの下のスクロールビューに送る
                    guard parts.count > 3, let amount = Int32(parts[3]) else { continue }
                    let location = point(1)
                    let screenPoint = window.convertPoint(toScreen: location)
                    let flipped = CGPoint(x: screenPoint.x, y: (NSScreen.screens.first?.frame.height ?? 0) - screenPoint.y)
                    if let cg = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: -amount, wheel2: 0, wheel3: 0) {
                        cg.location = flipped
                        if let event = NSEvent(cgEvent: cg), let target = window.contentView?.hitTest(window.contentView?.convert(location, from: nil) ?? location) {
                            target.scrollWheel(with: event)
                        }
                    }
                case "dropsource":
                    // dropsource 素材の番号 x y: サイドバーの素材をその位置に落としたことにする (受け取る側の確認用。ドラッグそのものは再現しない)
                    guard parts.count > 3, let index = Int(parts[1]),
                          let document = window.windowController?.document as? KasaneDocument,
                          document.state.sources.indices.contains(index)
                    else { continue }
                    let location = NSPoint(x: Double(parts[2]) ?? 0, y: height - (Double(parts[3]) ?? 0))
                    let pasteboard = NSPasteboard(name: NSPasteboard.Name("kasane-debug-drop"))
                    pasteboard.clearContents()
                    pasteboard.setString(document.state.sources[index].id.uuidString, forType: .string)
                    let info = DebugDraggingInfo(pasteboard: pasteboard, location: location, window: window)
                    let frameView = window.contentView?.superview
                    if let target = frameView?.hitTest(frameView?.convert(location, from: nil) ?? location) {
                        let operation = target.draggingEntered(info)
                        if !operation.isEmpty {
                            _ = target.performDragOperation(info)
                        }
                    }
                    continue
                case "hit":
                    // hit x y [パス]: その位置でクリックを受ける部品の名前を書き出す (区切り線の当たり判定の確認用)
                    let location = point(1)
                    let path = parts.count > 3 ? parts[3] : NSTemporaryDirectory() + "kasane-hit.txt"
                    let frameView = window.contentView?.superview
                    let hit = frameView?.hitTest(frameView?.convert(location, from: nil) ?? location)
                    let line = "\(parts[1]) \(parts[2]) -> \(hit.map { String(describing: type(of: $0)) } ?? "nil")\n"
                    if let handle = FileHandle(forWritingAtPath: path) {
                        handle.seekToEndOfFile()
                        handle.write(Data(line.utf8))
                        try? handle.close()
                    } else {
                        try? line.write(toFile: path, atomically: true, encoding: .utf8)
                    }
                    continue
                case "dump":
                    // ビューの階層と位置 (ウィンドウ左上原点)、safe area を書き出す。レイアウトの崩れを調べるため
                    let path = parts.count > 1 ? parts[1] : NSTemporaryDirectory() + "kasane-views.txt"
                    try? dumpViews(of: window).write(toFile: path, atomically: true, encoding: .utf8)
                    continue
                case "target":
                    // target プリセット: 以降の操作を、題名にその文字を含むウィンドウ (パネルなど) に送る。引数なしで書類のウィンドウに戻す
                    let title = parts.dropFirst().joined(separator: " ")
                    window = title.isEmpty ? documentWindow : NSApp.windows.first { $0.isVisible && $0.title.contains(title) } ?? documentWindow
                    height = window.frame.height
                    continue
                case "menu":
                    // menu 素材/未使用の素材をすべて外す: メニューの項目を、表示されている名前の並びで押す
                    let titles = parts.dropFirst().joined(separator: " ").split(separator: "/").map(String.init)
                    var item: NSMenuItem?
                    var menu = NSApp.mainMenu
                    for title in titles {
                        item = menu?.items.first { $0.title == title || $0.submenu?.title == title }
                        menu = item?.submenu
                    }
                    if let item {
                        _ = perform(item, in: window)
                    }
                    continue
                case "wait":
                    let seconds = parts.count > 1 ? Double(parts[1]) ?? 0.1 : 0.1
                    try? await Task.sleep(for: .seconds(seconds))
                    continue
                default:
                    continue
                }
                // ビューの描画とモデルの更新を 1 フレーム進める
                try? await Task.sleep(for: .milliseconds(16))
            }
        }
    }

    private static func dumpViews(of window: NSWindow) -> String {
        var lines = [
            "window \(window.frame.size) contentLayoutRect \(window.contentLayoutRect)",
            "firstResponder \(window.firstResponder.map { String(describing: type(of: $0)) } ?? "nil")",
        ]
        func visit(_ view: NSView, depth: Int) {
            guard depth < 14 else { return }
            let frame = view.convert(view.bounds, to: nil)
            let top = window.frame.height - frame.maxY
            let insets = view.safeAreaInsets
            var line = String(repeating: "  ", count: depth) + "\(type(of: view)) x=\(Int(frame.minX)) y=\(Int(top)) w=\(Int(frame.width)) h=\(Int(frame.height))"
            if insets.top != 0 || insets.left != 0 || insets.right != 0 { line += " safe(t=\(insets.top) l=\(insets.left) r=\(insets.right))" }
            if view.isHidden { line += " hidden" }
            if let text = (view as? NSTextField)?.stringValue, !text.isEmpty { line += " \"\(text.prefix(30))\"" }
            lines.append(line)
            for subview in view.subviews { visit(subview, depth: depth + 1) }
        }
        if let frameView = window.contentView?.superview {
            visit(frameView, depth: 0)
        }
        return lines.joined(separator: "\n")
    }

    private static func send(_ type: NSEvent.EventType, at point: NSPoint, flags: NSEvent.ModifierFlags, in window: NSWindow, clickCount: Int = 1) {
        guard let event = NSEvent.mouseEvent(
            with: type,
            location: point,
            modifierFlags: flags,
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 0,
            clickCount: clickCount,
            pressure: type == .leftMouseUp ? 0 : 1
        ) else { return }
        if type == .mouseMoved {
            // 移動はウィンドウがキーでないと配られないので、カーソルの下のビューへ直接渡す
            window.contentView?.hitTest(window.contentView?.convert(point, from: nil) ?? point)?.mouseMoved(with: event)
        } else {
            if type == .leftMouseDown {
                // キーウィンドウなら AppKit が押した部品にフォーカスを移すが、背面のウィンドウでは移らないので同じことをする
                let frameView = window.contentView?.superview
                var view = frameView?.hitTest(frameView?.convert(point, from: nil) ?? point)
                while let current = view, !current.acceptsFirstResponder {
                    view = current.superview
                }
                if let view {
                    window.makeFirstResponder(view)
                }
            }
            // イベントの列に入れる。区切り線のドラッグのように、押したあと自分でイベントを待つ部品にも届くように
            NSApp.postEvent(event, atStart: false)
        }
    }

    private static func sendKey(_ name: String, flags: NSEvent.ModifierFlags, in window: NSWindow) {
        let special: [String: (String, UInt16)] = [
            "return": ("\r", 36), "escape": ("\u{1B}", 53), "tab": ("\t", 48), "delete": ("\u{7F}", 51),
            "left": (String(UnicodeScalar(NSLeftArrowFunctionKey)!), 123), "right": (String(UnicodeScalar(NSRightArrowFunctionKey)!), 124),
            "down": (String(UnicodeScalar(NSDownArrowFunctionKey)!), 125), "up": (String(UnicodeScalar(NSUpArrowFunctionKey)!), 126),
        ]
        let (characters, keyCode) = special[name] ?? (name, 0)
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            guard let event = NSEvent.keyEvent(
                with: type,
                location: .zero,
                modifierFlags: flags,
                timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber,
                context: nil,
                characters: characters,
                charactersIgnoringModifiers: characters,
                isARepeat: false,
                keyCode: keyCode
            ) else { continue }
            // 本物のキー入力と同じく、ウィンドウに届ける前にメニューのキー (⌫ の「サーフェスを削除」など) を試す
            if type == .keyDown, performMenuKey(event, in: window) || (flags.contains(.command) && NSApp.mainMenu?.performKeyEquivalent(with: event) == true) {
                return
            }
            window.sendEvent(event)
        }
    }

    /// メニューのキーを、このウィンドウの応答チェーン (選択中の部品 → ウィンドウ → 書類 → アプリ) で探して送る。
    /// 背面のアプリには NSApp.keyWindow が無く、メニューの performKeyEquivalent では書類まで届かないため。
    private static func performMenuKey(_ event: NSEvent, in window: NSWindow) -> Bool {
        guard let item = menuItem(matching: event, in: NSApp.mainMenu) else { return false }
        return perform(item, in: window)
    }

    /// メニュー項目を、このウィンドウの応答チェーンで受ける相手に送る。無効な項目は押さない (押したことにはする)。
    private static func perform(_ item: NSMenuItem, in window: NSWindow) -> Bool {
        guard let action = item.action else { return false }
        var targets: [AnyObject] = []
        var responder: NSResponder? = window.firstResponder
        while let current = responder {
            targets.append(current)
            responder = current.nextResponder
        }
        if let delegate = window.delegate { targets.append(delegate) }
        if let controller = window.windowController {
            targets.append(controller)
            if let document = controller.document { targets.append(document as AnyObject) }
        }
        targets.append(NSApp)
        if let delegate = NSApp.delegate { targets.append(delegate) }
        guard let target = targets.first(where: { $0.responds(to: action) }) else { return false }
        if let validator = target as? NSMenuItemValidation, !validator.validateMenuItem(item) { return true }
        if let validator = target as? NSUserInterfaceValidations, !validator.validateUserInterfaceItem(item) { return true }
        NSApp.sendAction(action, to: target, from: item)
        return true
    }

    /// キーと修飾キーが合うメニュー項目。大文字のキーは Shift 付き、⌫ (U+0008) は Delete キー (U+007F) と同じに扱う。
    private static func menuItem(matching event: NSEvent, in menu: NSMenu?) -> NSMenuItem? {
        guard let menu else { return nil }
        let relevant: NSEvent.ModifierFlags = [.command, .shift, .option, .control]
        let flags = event.modifierFlags.intersection(relevant)
        let characters = (event.charactersIgnoringModifiers ?? "").lowercased()
        for item in menu.items {
            if let found = menuItem(matching: event, in: item.submenu) { return found }
            guard !item.keyEquivalent.isEmpty else { continue }
            var mask = item.keyEquivalentModifierMask.intersection(relevant)
            if item.keyEquivalent != item.keyEquivalent.lowercased() { mask.insert(.shift) }
            let key = item.keyEquivalent.lowercased().replacingOccurrences(of: "\u{8}", with: "\u{7F}")
            if key == characters, mask == flags { return item }
        }
        return nil
    }
}

/// 開発用: 起動引数 `-KasaneDebugScreen <builtin か、画面の名前の一部>` で、アプリのウィンドウ (出力ウィンドウ以外) をその画面に置き、
/// 起動しても前面に出ないようにする。自動で確かめている間、もう一方の画面で別の作業を続けられるように。
@MainActor
enum DebugScreenPinning {
    static var screenName: String? {
        UserDefaults.standard.string(forKey: "KasaneDebugScreen")
    }

    /// 起動時に自分を前面に出してよいか。
    static var allowsActivation: Bool { screenName == nil }

    private static var placed: Set<ObjectIdentifier> = []

    /// "builtin" は Mac 本体の画面 (画面の名前は言語で変わるので)。それ以外は名前の一部で探す。
    private static func targetScreen(named name: String) -> NSScreen? {
        if name.lowercased() == "builtin" {
            return NSScreen.screens.first { screen in
                (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber).map { CGDisplayIsBuiltin($0.uint32Value) != 0 } ?? false
            }
        }
        return NSScreen.screens.first { $0.localizedName.localizedCaseInsensitiveContains(name) }
    }

    static func install() {
        guard screenName != nil else { return }
        NotificationCenter.default.addObserver(forName: NSApplication.didUpdateNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { placeNewWindows() }
        }
        // 背面のままだとイベントが来ず didUpdate が出ないことがあるので、新しいウィンドウを定期的にも確かめる
        let timer = Timer(timeInterval: 0.2, repeats: true) { _ in
            MainActor.assumeIsolated { placeNewWindows() }
        }
        RunLoop.main.add(timer, forMode: .common)
    }

    /// まだ置いていない表示中のウィンドウを、指定の画面の中央へ移す (一度だけ。そのあとは動かさない)。
    private static func placeNewWindows() {
        guard let name = screenName, let screen = targetScreen(named: name) else { return }
        for window in NSApp.windows where window.isVisible && !(window is OutputWindow) && !placed.contains(ObjectIdentifier(window)) {
            placed.insert(ObjectIdentifier(window))
            guard window.screen != screen else { continue }
            let visible = screen.visibleFrame
            var frame = window.frame
            frame.size.width = min(frame.width, visible.width)
            frame.size.height = min(frame.height, visible.height)
            frame.origin.x = visible.midX - frame.width / 2
            frame.origin.y = visible.midY - frame.height / 2
            window.setFrame(frame, display: true, animate: false)
        }
    }
}

/// `dropsource` で使う、ドロップの情報の代わり。
final class DebugDraggingInfo: NSObject, NSDraggingInfo {
    private let pasteboard: NSPasteboard
    private let location: NSPoint
    private weak var window: NSWindow?

    init(pasteboard: NSPasteboard, location: NSPoint, window: NSWindow) {
        self.pasteboard = pasteboard
        self.location = location
        self.window = window
    }

    var draggingDestinationWindow: NSWindow? { window }
    var draggingSourceOperationMask: NSDragOperation { .copy }
    var draggingLocation: NSPoint { location }
    var draggedImageLocation: NSPoint { location }
    var draggedImage: NSImage? { nil }
    var draggingPasteboard: NSPasteboard { pasteboard }
    var draggingSource: Any? { nil }
    var draggingSequenceNumber: Int { 1 }
    func slideDraggedImage(to screenPoint: NSPoint) {}
    var draggingFormation: NSDraggingFormation = .default
    var animatesToDestination: Bool = false
    var numberOfValidItemsForDrop: Int = 1
    func enumerateDraggingItems(options enumOpts: NSDraggingItemEnumerationOptions = [], for view: NSView?, classes classArray: [AnyClass], searchOptions: [NSPasteboard.ReadingOptionKey: Any] = [:], using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }
    func resetSpringLoading() {}
}
#endif

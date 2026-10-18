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
        guard let window = NSApp.orderedWindows.first(where: { $0.windowController is MainWindowController && $0.isVisible }) else { return }
        let commands = script.split(separator: ";").map { $0.split(separator: " ").map(String.init) }
        let height = window.frame.height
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
                case "dump":
                    // ビューの階層と位置 (ウィンドウ左上原点)、safe area を書き出す。レイアウトの崩れを調べるため
                    let path = parts.count > 1 ? parts[1] : NSTemporaryDirectory() + "kasane-views.txt"
                    try? dumpViews(of: window).write(toFile: path, atomically: true, encoding: .utf8)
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
        var lines = ["window \(window.frame.size) contentLayoutRect \(window.contentLayoutRect)"]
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
            window.sendEvent(event)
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
            if type == .keyDown, flags.contains(.command), NSApp.mainMenu?.performKeyEquivalent(with: event) == true {
                return
            }
            window.sendEvent(event)
        }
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
#endif

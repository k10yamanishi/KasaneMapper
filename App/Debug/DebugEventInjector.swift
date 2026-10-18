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
        guard let window = NSApp.windows.first(where: { $0.windowController is MainWindowController && $0.isVisible }) else { return }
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
#endif

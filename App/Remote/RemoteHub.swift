import Foundation

/// OSC / MIDI / Web リモコンの受け口をまとめて持つ。設定は UserDefaults に保存し、起動時に復元する。
@MainActor
final class RemoteHub {
    static let shared = RemoteHub()
    static let oscPort: UInt16 = 9000
    static let webPort: UInt16 = 9001

    private var osc: OSCServer?
    private var midi: MIDIReceiver?
    private var web: WebRemoteServer?
    /// 直近の起動エラー (ポートが使えないなど)。
    private(set) var lastError: String?

    private let defaults = UserDefaults.standard

    var isOSCEnabled: Bool {
        get { defaults.bool(forKey: "KasaneOSCEnabled") }
        set {
            defaults.set(newValue, forKey: "KasaneOSCEnabled")
            apply()
        }
    }

    var isWebRemoteEnabled: Bool {
        get { defaults.bool(forKey: "KasaneWebRemoteEnabled") }
        set {
            defaults.set(newValue, forKey: "KasaneWebRemoteEnabled")
            apply()
        }
    }

    /// iPhone / iPad で開く URL の候補。
    var webRemoteURLs: [String] { WebRemoteServer.urls(port: Self.webPort) }

    var isMIDIEnabled: Bool {
        get { defaults.bool(forKey: "KasaneMIDIEnabled") }
        set {
            defaults.set(newValue, forKey: "KasaneMIDIEnabled")
            apply()
        }
    }

    /// MIDI の固定割り当てを OSC と同じコマンドに翻訳する。
    private static func handle(_ event: MIDIReceiver.Event) {
        switch event {
        case .noteOn(let note, _):
            switch note {
            case 60...68: RemoteCommands.handle(address: "/scene/\(note - 59)", arguments: [])
            case 69: RemoteCommands.handle(address: "/blackout", arguments: [])
            case 70: RemoteCommands.handle(address: "/pattern", arguments: [])
            case 71: RemoteCommands.handle(address: "/playpause", arguments: [])
            default: break
            }
        case .controlChange(let controller, let value):
            if controller == 7 || controller == 1 {
                RemoteCommands.handle(address: "/brightness", arguments: [.float(Float(value) / 127)])
            }
        case .programChange(let program):
            RemoteCommands.handle(address: "/scene/\(program + 1)", arguments: [])
        }
    }

    /// 設定に合わせて受け口を起動 / 停止する。
    func apply() {
        if isWebRemoteEnabled {
            if web == nil {
                let server = WebRemoteServer(port: Self.webPort)
                do {
                    try server.start()
                    web = server
                    lastError = nil
                } catch {
                    lastError = error.localizedDescription
                }
            }
        } else {
            web?.stop()
            web = nil
        }
        if isMIDIEnabled {
            if midi == nil {
                let receiver = MIDIReceiver()
                receiver.onEvent = { event in Self.handle(event) }
                do {
                    try receiver.start()
                    midi = receiver
                    lastError = nil
                } catch {
                    lastError = error.localizedDescription
                }
            }
        } else {
            midi?.stop()
            midi = nil
        }
        if isOSCEnabled {
            if osc == nil {
                let server = OSCServer(port: Self.oscPort)
                server.onMessage = { message in
                    RemoteCommands.handle(address: message.address, arguments: message.arguments)
                }
                do {
                    try server.start()
                    osc = server
                    lastError = nil
                } catch {
                    lastError = error.localizedDescription
                }
            }
        } else {
            osc?.stop()
            osc = nil
        }
    }
}

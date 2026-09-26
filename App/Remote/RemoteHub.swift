import Foundation

/// OSC / MIDI / Web リモコンの受け口をまとめて持つ。設定は UserDefaults に保存し、起動時に復元する。
@MainActor
final class RemoteHub {
    static let shared = RemoteHub()
    static let oscPort: UInt16 = 9000

    private var osc: OSCServer?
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

    /// 設定に合わせて受け口を起動 / 停止する。
    func apply() {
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

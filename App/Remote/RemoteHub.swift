import Foundation
import KasaneCore
import Observation

/// OSC / MIDI / Web リモコンの受け口と、MIDI / OSC の割り当て (ラーン) をまとめて持つ。
/// 受け口のオン / オフと割り当ては UserDefaults に保存し (機材はその Mac に付くものなので書類ではなくアプリの設定)、起動時に復元する。
@MainActor
@Observable
final class RemoteHub {
    static let shared = RemoteHub()
    static let oscPort: UInt16 = 9000
    static let webPort: UInt16 = 9001

    @ObservationIgnored private var osc: OSCServer?
    @ObservationIgnored private var midi: MIDIReceiver?
    @ObservationIgnored private var web: WebRemoteServer?
    /// 直近の起動エラー (ポートが使えないなど)。
    private(set) var lastError: String?
    /// 設定の変更を割り当ての画面へ伝えるための版数 (UserDefaults の値は監視されないので)。
    private(set) var settingsRevision = 0

    @ObservationIgnored private let defaults = UserDefaults.standard
    private static let mappingsKey = "KasaneRemoteMappings"

    init() {
        if let data = defaults.data(forKey: Self.mappingsKey),
           let saved = try? JSONDecoder().decode(RemoteMappingTable.self, from: data) {
            mappings = saved
        } else {
            mappings = .defaults
        }
    }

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

    // MARK: - Mapping (ラーン)

    /// MIDI / OSC → 操作の住所。
    private(set) var mappings: RemoteMappingTable {
        didSet {
            if let data = try? JSONEncoder().encode(mappings) {
                defaults.set(data, forKey: Self.mappingsKey)
            }
        }
    }

    /// ラーン中の操作の住所。次に届いた MIDI のノート / CC か OSC をこれに割り当てる (その 1 回は実行しない)。
    private(set) var learningAddress: String?
    /// 最後に受けたもの (割り当ての画面に出して、機器から届いているか確かめられるようにする)。
    private(set) var lastReceived: String?

    func beginLearning(address: String) {
        learningAddress = address
    }

    func cancelLearning() {
        learningAddress = nil
    }

    func clearMapping(address: String) {
        mappings.clear(address: address)
    }

    func resetMappings() {
        mappings = .defaults
        learningAddress = nil
    }

    /// ラーン中なら割り当てて true を返す。
    private func learn(_ trigger: RemoteMapping.Trigger) -> Bool {
        guard let address = learningAddress else { return false }
        mappings.assign(trigger, to: address)
        learningAddress = nil
        return true
    }

    /// 割り当てに出す短い説明 (例: "CC 21 · ch 1"、"Note 60"、"/1/push1")。
    static func describe(_ trigger: RemoteMapping.Trigger) -> String {
        func channel(_ c: Int?) -> String {
            c.map { String(format: L(" · ch %lld"), $0 + 1) } ?? ""
        }
        switch trigger {
        case .midiNote(let c, let note): return String(format: L("Note %lld"), note) + channel(c)
        case .midiControl(let c, let controller): return String(format: L("CC %lld"), controller) + channel(c)
        case .osc(let address): return address
        }
    }

    private func handle(_ event: MIDIReceiver.Event) {
        let trigger: RemoteMapping.Trigger
        var arguments: [OSCArgument] = []
        switch event {
        case .noteOn(let channel, let note, let velocity):
            trigger = .midiNote(channel: channel, note: note)
            lastReceived = Self.describe(trigger) + " (\(velocity))"
        case .controlChange(let channel, let controller, let value):
            trigger = .midiControl(channel: channel, controller: controller)
            arguments = [.float(Float(value) / 127)]
            lastReceived = Self.describe(trigger) + " = \(value)"
        case .programChange(let channel, let program):
            // プログラムチェンジ N はシーン N+1 (固定)
            lastReceived = String(format: L("Program %lld"), program) + String(format: L(" · ch %lld"), channel + 1)
            guard learningAddress == nil else { return }
            RemoteCommands.handle(address: "/scene/\(program + 1)", arguments: [])
            return
        }
        if learn(trigger) { return }
        for address in mappings.addresses(for: trigger) {
            RemoteCommands.handle(address: address, arguments: arguments)
        }
    }

    /// 割り当てがあればその住所に読み替え、無ければ届いた住所のまま実行する。
    private func handle(_ message: OSCMessage) {
        let trigger = RemoteMapping.Trigger.osc(address: message.address)
        let values = message.arguments.compactMap(\.doubleValue).map { $0.formatted(.number.precision(.fractionLength(0...2))) }
        lastReceived = ([message.address] + values).joined(separator: " ")
        if learn(trigger) { return }
        let mapped = mappings.addresses(for: trigger)
        if mapped.isEmpty {
            RemoteCommands.handle(address: message.address, arguments: message.arguments)
        } else {
            for address in mapped {
                RemoteCommands.handle(address: address, arguments: message.arguments)
            }
        }
    }

    // MARK: - Servers

    /// 設定に合わせて受け口を起動 / 停止する。
    func apply() {
        settingsRevision += 1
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
                receiver.onEvent = { [weak self] event in self?.handle(event) }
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
                server.onMessage = { [weak self] message in self?.handle(message) }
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

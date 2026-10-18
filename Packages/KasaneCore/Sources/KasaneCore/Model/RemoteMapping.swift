import Foundation

/// MIDI や OSC で届いたものを、アプリの操作の住所 (OSC と同じ `/scene/1` や `/surface/面の名前/opacity`) に読み替える割り当て。
///
/// 住所はインスペクタの項目名と同じなので、OSC を直接送れる機器はそのまま使える。
/// MIDI のつまみや、TouchOSC の既定のレイアウトのように住所を変えられない機器は、ここで割り当てる (ラーン)。
public struct RemoteMapping: Codable, Sendable, Equatable, Identifiable {
    public enum Trigger: Codable, Sendable, Hashable {
        /// ノートオン。`channel` は 0〜15、nil ならどのチャンネルでも。
        case midiNote(channel: Int?, note: Int)
        /// コントロールチェンジ。値は 0〜1 にして渡す。
        case midiControl(channel: Int?, controller: Int)
        /// 別の住所で届いた OSC。引数はそのまま渡す。
        case osc(address: String)

        public var isMIDI: Bool {
            if case .osc = self { return false }
            return true
        }

        /// 同じボタンやつまみか。チャンネルが nil の割り当ては、どのチャンネルとも一致する。
        public func matches(_ incoming: Trigger) -> Bool {
            switch (self, incoming) {
            case (.midiNote(let c1, let n1), .midiNote(let c2, let n2)):
                return n1 == n2 && (c1 == nil || c2 == nil || c1 == c2)
            case (.midiControl(let c1, let n1), .midiControl(let c2, let n2)):
                return n1 == n2 && (c1 == nil || c2 == nil || c1 == c2)
            case (.osc(let a1), .osc(let a2)):
                return a1 == a2
            default:
                return false
            }
        }
    }

    public var id: UUID
    public var trigger: Trigger
    /// 実行する操作の住所。
    public var address: String

    public init(id: UUID = UUID(), trigger: Trigger, address: String) {
        self.id = id
        self.trigger = trigger
        self.address = address
    }
}

/// 割り当ての一覧。1 つの操作には MIDI と OSC をそれぞれ 1 つまで、1 つのボタン / つまみは 1 つの操作にだけ割り当てる。
public struct RemoteMappingTable: Codable, Sendable, Equatable {
    public var mappings: [RemoteMapping]

    public init(mappings: [RemoteMapping] = []) {
        self.mappings = mappings
    }

    /// 最初から入っている MIDI の割り当て (どのチャンネルでも)。
    /// ノート 60〜68 = シーン 1〜9、69 = ブラックアウト、70 = 位置合わせパターン、71 = 再生 / 一時停止、CC 7 と CC 1 = 全出力の明るさ。
    public static let defaults: RemoteMappingTable = {
        var mappings = (0..<9).map { RemoteMapping(trigger: .midiNote(channel: nil, note: 60 + $0), address: "/scene/\($0 + 1)") }
        mappings += [
            RemoteMapping(trigger: .midiNote(channel: nil, note: 69), address: "/blackout"),
            RemoteMapping(trigger: .midiNote(channel: nil, note: 70), address: "/pattern"),
            RemoteMapping(trigger: .midiNote(channel: nil, note: 71), address: "/playpause"),
            RemoteMapping(trigger: .midiControl(channel: nil, controller: 7), address: "/brightness"),
            RemoteMapping(trigger: .midiControl(channel: nil, controller: 1), address: "/brightness"),
        ]
        return RemoteMappingTable(mappings: mappings)
    }()

    /// 届いたものに割り当てた住所。
    public func addresses(for incoming: RemoteMapping.Trigger) -> [String] {
        mappings.filter { $0.trigger.matches(incoming) }.map(\.address)
    }

    /// その操作に割り当てたもの (MIDI、OSC の順)。
    public func triggers(for address: String) -> [RemoteMapping.Trigger] {
        mappings.filter { $0.address == address }.map(\.trigger).sorted { $0.isMIDI && !$1.isMIDI }
    }

    /// ラーンした結果を登録する。同じボタン / つまみの古い割り当てと、その操作の同じ種類 (MIDI / OSC) の古い割り当ては外す。
    public mutating func assign(_ trigger: RemoteMapping.Trigger, to address: String) {
        mappings.removeAll { $0.trigger.matches(trigger) || ($0.address == address && $0.trigger.isMIDI == trigger.isMIDI) }
        mappings.append(RemoteMapping(trigger: trigger, address: address))
    }

    /// その操作の割り当てを全部外す。
    public mutating func clear(address: String) {
        mappings.removeAll { $0.address == address }
    }
}

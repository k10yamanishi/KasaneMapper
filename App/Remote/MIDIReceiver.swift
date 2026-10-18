import CoreMIDI
import Foundation

/// MIDI の入力。つながっている全ての入力ポートから受け、メインスレッドで `onEvent` に渡す。
/// 何をするかは `RemoteHub` の割り当て (RemoteMappingTable) で決める。チャンネルは 0〜15。
@MainActor
final class MIDIReceiver {
    enum Event: Sendable {
        case noteOn(channel: Int, note: Int, velocity: Int)
        case controlChange(channel: Int, controller: Int, value: Int)
        case programChange(channel: Int, program: Int)
    }

    var onEvent: (@MainActor (Event) -> Void)?
    private var client = MIDIClientRef()
    private var port = MIDIPortRef()
    private var isRunning = false

    func start() throws {
        guard !isRunning else { return }
        // CoreMIDI は受信と通知のブロックを自分のスレッドから呼ぶ。ここ (MainActor) で書いたクロージャは MainActor のものと
        // みなされ、別スレッドから呼ばれた時点で Swift 6 の実行時チェックで落ちるので、ブロックは nonisolated な関数で作る
        let deliver: @Sendable ([Event]) -> Void = { [weak self] events in
            Task { @MainActor in
                for event in events {
                    self?.onEvent?(event)
                }
            }
        }
        let reconnect: @Sendable () -> Void = { [weak self] in
            Task { @MainActor in self?.connectAllSources() }
        }
        var status = MIDIClientCreateWithBlock("Kasane Mapper" as CFString, &client, Self.makeNotifyBlock(reconnect))
        guard status == noErr else { throw MIDIError.status(status) }
        status = MIDIInputPortCreateWithProtocol(client, "Input" as CFString, ._1_0, &port, Self.makeReceiveBlock(deliver))
        guard status == noErr else { throw MIDIError.status(status) }
        isRunning = true
        connectAllSources()
    }

    /// 機器の抜き差しで入力元をつなぎ直す。
    private nonisolated static func makeNotifyBlock(_ reconnect: @escaping @Sendable () -> Void) -> MIDINotifyBlock {
        { notification in
            if notification.pointee.messageID == .msgSetupChanged {
                reconnect()
            }
        }
    }

    private nonisolated static func makeReceiveBlock(_ deliver: @escaping @Sendable ([Event]) -> Void) -> MIDIReceiveBlock {
        { eventList, _ in
            let events = parse(eventList)
            guard !events.isEmpty else { return }
            deliver(events)
        }
    }

    func stop() {
        guard isRunning else { return }
        MIDIPortDispose(port)
        MIDIClientDispose(client)
        port = 0
        client = 0
        isRunning = false
    }

    private func connectAllSources() {
        guard isRunning else { return }
        for index in 0..<MIDIGetNumberOfSources() {
            MIDIPortConnectSource(port, MIDIGetSource(index), nil)
        }
    }

    /// MIDI 1.0 のチャンネルメッセージだけを取り出す (UMP の 32 bit ワード)。
    private nonisolated static func parse(_ eventList: UnsafePointer<MIDIEventList>) -> [Event] {
        var events: [Event] = []
        var packet = eventList.pointee.packet
        for _ in 0..<Int(eventList.pointee.numPackets) {
            let count = Int(packet.wordCount)
            withUnsafeBytes(of: &packet.words) { raw in
                let words = raw.bindMemory(to: UInt32.self)
                var index = 0
                while index < min(count, words.count) {
                    let word = words[index]
                    let type = word >> 28
                    if type == 2 { // MIDI 1.0 channel voice
                        let status = Int((word >> 16) & 0xF0)
                        let channel = Int((word >> 16) & 0x0F)
                        let data1 = Int((word >> 8) & 0x7F)
                        let data2 = Int(word & 0x7F)
                        switch status {
                        case 0x90 where data2 > 0: events.append(.noteOn(channel: channel, note: data1, velocity: data2))
                        case 0xB0: events.append(.controlChange(channel: channel, controller: data1, value: data2))
                        case 0xC0: events.append(.programChange(channel: channel, program: data1))
                        default: break
                        }
                        index += 1
                    } else if type == 4 {
                        index += 2 // MIDI 2.0 channel voice は 64 bit。今は扱わない
                    } else if type == 3 || type == 5 {
                        index += type == 3 ? 2 : 4
                    } else {
                        index += 1
                    }
                }
            }
            packet = MIDIEventPacketNext(&packet).pointee
        }
        return events
    }

    enum MIDIError: LocalizedError {
        case status(OSStatus)
        var errorDescription: String? { "CoreMIDI error \(status)" }
        private var status: OSStatus { if case .status(let s) = self { return s } else { return 0 } }
    }
}

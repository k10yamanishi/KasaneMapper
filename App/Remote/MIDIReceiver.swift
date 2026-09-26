import CoreMIDI
import Foundation

/// MIDI の入力。つながっている全ての入力ポートから受け、メインスレッドで `onEvent` に渡す。
/// 割り当ては固定 (docs/USAGE.md): ノート 60〜68 = シーン 1〜9、69 = ブラックアウト、70 = 位置合わせパターン、71 = 再生 / 一時停止、
/// CC 7 (または 1) = 全出力の明るさ、プログラムチェンジ N = シーン N+1。
@MainActor
final class MIDIReceiver {
    enum Event: Sendable {
        case noteOn(note: Int, velocity: Int)
        case controlChange(controller: Int, value: Int)
        case programChange(program: Int)
    }

    var onEvent: (@MainActor (Event) -> Void)?
    private var client = MIDIClientRef()
    private var port = MIDIPortRef()
    private var isRunning = false

    func start() throws {
        guard !isRunning else { return }
        var status = MIDIClientCreateWithBlock("Kasane Mapper" as CFString, &client) { [weak self] notification in
            // 機器の抜き差しで入力元をつなぎ直す
            if notification.pointee.messageID == .msgSetupChanged {
                Task { @MainActor in self?.connectAllSources() }
            }
        }
        guard status == noErr else { throw MIDIError.status(status) }
        status = MIDIInputPortCreateWithProtocol(client, "Input" as CFString, ._1_0, &port) { [weak self] eventList, _ in
            let events = Self.parse(eventList)
            guard !events.isEmpty else { return }
            Task { @MainActor in
                for event in events {
                    self?.onEvent?(event)
                }
            }
        }
        guard status == noErr else { throw MIDIError.status(status) }
        isRunning = true
        connectAllSources()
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
                        let data1 = Int((word >> 8) & 0x7F)
                        let data2 = Int(word & 0x7F)
                        switch status {
                        case 0x90 where data2 > 0: events.append(.noteOn(note: data1, velocity: data2))
                        case 0xB0: events.append(.controlChange(controller: data1, value: data2))
                        case 0xC0: events.append(.programChange(program: data1))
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

import Foundation
import Testing
@testable import KasaneCore

@Suite struct RemoteMappingTests {
    @Test func defaultsKeepTheFixedMIDILayout() {
        let table = RemoteMappingTable.defaults
        #expect(table.addresses(for: .midiNote(channel: 3, note: 60)) == ["/scene/1"])
        #expect(table.addresses(for: .midiNote(channel: 0, note: 68)) == ["/scene/9"])
        #expect(table.addresses(for: .midiNote(channel: 0, note: 69)) == ["/blackout"])
        #expect(table.addresses(for: .midiControl(channel: 9, controller: 7)) == ["/brightness"])
        #expect(table.addresses(for: .midiNote(channel: 0, note: 72)).isEmpty)
    }

    @Test func learningReplacesTheOldControlAndTheOldTarget() {
        var table = RemoteMappingTable.defaults
        // CC 21 (チャンネル 1) を面の不透明度に
        table.assign(.midiControl(channel: 0, controller: 21), to: "/surface/A/opacity")
        #expect(table.addresses(for: .midiControl(channel: 0, controller: 21)) == ["/surface/A/opacity"])
        // 別のチャンネルの CC 21 は別物
        #expect(table.addresses(for: .midiControl(channel: 1, controller: 21)).isEmpty)
        // 同じ操作に別のつまみを割り当てると、前のつまみは外れる
        table.assign(.midiControl(channel: 0, controller: 22), to: "/surface/A/opacity")
        #expect(table.addresses(for: .midiControl(channel: 0, controller: 21)).isEmpty)
        // ブラックアウトのノート 69 を別の操作に割り当てると、ブラックアウトからは外れる
        table.assign(.midiNote(channel: nil, note: 69), to: "/pattern")
        #expect(table.addresses(for: .midiNote(channel: 0, note: 69)) == ["/pattern"])
        #expect(table.triggers(for: "/blackout").isEmpty)
        #expect(table.triggers(for: "/pattern") == [.midiNote(channel: nil, note: 69)])
    }

    @Test func oscAndMIDICanShareATarget() throws {
        var table = RemoteMappingTable()
        table.assign(.midiNote(channel: 0, note: 36), to: "/blackout")
        table.assign(.osc(address: "/1/push1"), to: "/blackout")
        #expect(table.triggers(for: "/blackout") == [.midiNote(channel: 0, note: 36), .osc(address: "/1/push1")])
        #expect(table.addresses(for: .osc(address: "/1/push1")) == ["/blackout"])
        let decoded = try JSONDecoder().decode(RemoteMappingTable.self, from: try JSONEncoder().encode(table))
        #expect(decoded == table)
        table.clear(address: "/blackout")
        #expect(table.mappings.isEmpty)
    }
}

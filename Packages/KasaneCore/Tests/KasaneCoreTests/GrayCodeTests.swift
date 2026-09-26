import Testing
@testable import KasaneCore

@Suite struct GrayCodeTests {
    @Test func encodeDecodeRoundTrip() {
        for value in 0..<2048 {
            #expect(GrayCode.decode(GrayCode.encode(value)) == value)
        }
        #expect(GrayCode.bitCount(for: 1920) == 11)
        #expect(GrayCode.bitCount(for: 1024) == 10)
        #expect(GrayCode.bitCount(for: 1025) == 11)
    }

    @Test func stripesReconstructPosition() {
        let size = 1920
        let bits = GrayCode.bitCount(for: size)
        for position in [0, 1, 2, 511, 512, 1000, 1919] {
            let observed = (0..<bits).map { GrayCode.isBright(position: position, bit: $0, bitCount: bits) }
            #expect(GrayCode.position(fromBits: observed) == position)
        }
    }

    @Test func adjacentPositionsDifferInOneBit() {
        let bits = GrayCode.bitCount(for: 256)
        for position in 0..<255 {
            let a = (0..<bits).map { GrayCode.isBright(position: position, bit: $0, bitCount: bits) }
            let b = (0..<bits).map { GrayCode.isBright(position: position + 1, bit: $0, bitCount: bits) }
            #expect(zip(a, b).filter { $0 != $1 }.count == 1)
        }
    }
}

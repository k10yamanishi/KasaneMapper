import Foundation

/// 構造化光 (グレイコード) でプロジェクターの画素とカメラの画素を対応づけるための符号化と復号。
///
/// 出力に「ビットごとの縞」とその反転を順に映し、カメラで撮った明暗の差から各カメラ画素のプロジェクター座標を復元する。
public enum GrayCode {
    /// `size` 画素を表すのに必要なビット数。
    public static func bitCount(for size: Int) -> Int {
        var bits = 1
        while (1 << bits) < size { bits += 1 }
        return bits
    }

    public static func encode(_ value: Int) -> Int {
        value ^ (value >> 1)
    }

    public static func decode(_ gray: Int) -> Int {
        var value = gray
        var shift = 1
        while (gray >> shift) > 0 {
            value ^= gray >> shift
            shift += 1
        }
        return value
    }

    /// 縞パターンの 1 ビット分。座標 `position` (0..<size) の画素がそのビットで明るいか。
    /// `bit` は 0 が最上位 (一番太い縞)。
    public static func isBright(position: Int, bit: Int, bitCount: Int) -> Bool {
        let gray = encode(position)
        return (gray >> (bitCount - 1 - bit)) & 1 == 1
    }

    /// カメラ画素ごとに観測したビット列 (最上位から) をプロジェクター座標に戻す。
    public static func position(fromBits bits: [Bool]) -> Int {
        var gray = 0
        for bit in bits {
            gray = (gray << 1) | (bit ? 1 : 0)
        }
        return decode(gray)
    }
}

import Foundation

/// 面ごとの縁のフェード。面の幅 (高さ) に対する比率 (0...0.5) で、その分だけ縁をなだらかに透明にする。
/// 隣の面と重なる側に入れて継ぎ目を目立たなくする。出力単位のエッジブレンドとは別。
public struct EdgeFade: Codable, Sendable, Equatable {
    public var left: Double
    public var right: Double
    public var top: Double
    public var bottom: Double

    public static let none = EdgeFade()

    public init(left: Double = 0, right: Double = 0, top: Double = 0, bottom: Double = 0) {
        self.left = left
        self.right = right
        self.top = top
        self.bottom = bottom
    }

    public var isActive: Bool {
        left > 0 || right > 0 || top > 0 || bottom > 0
    }
}

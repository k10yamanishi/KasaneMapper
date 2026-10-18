import AppKit

/// キャンバスの左右の縁。ここはペインの区切り線をつかむ範囲 (WideDividerSplitViewController) に重なるので、
/// キャンバスはカーソルを設定しない。設定すると区切り線の「⇔」のカーソルがすぐ上書きされて、つかめなくなる。
enum CanvasEdge {
    static let margin: CGFloat = 6

    /// 左右の縁の近く (外に出た位置も含む) か。
    static func isNearSide(_ point: CGPoint, in bounds: CGRect) -> Bool {
        point.x < bounds.minX + margin || point.x > bounds.maxX - margin
    }
}

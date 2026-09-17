import AppKit

/// 接続中のディスプレイ 1 台分の情報。
///
/// `NSScreen` は抜き差しで同一性が保てないので、`CGDirectDisplayID` と UUID を持って照合する。
/// UUID はプロジェクト保存時に `OutputDisplay.displayUUID` として使う。
struct DisplayInfo: Identifiable, Equatable {
    let id: CGDirectDisplayID
    let uuid: String?
    let name: String
    /// グローバル座標 (ポイント)。
    let frame: NSRect
    let pixelWidth: Int
    let pixelHeight: Int
    let isMain: Bool

    init?(screen: NSScreen) {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        guard let number = screen.deviceDescription[key] as? NSNumber else { return nil }
        let displayID = CGDirectDisplayID(number.uint32Value)

        id = displayID
        name = screen.localizedName
        frame = screen.frame
        // CGDisplayPixelsWide は Retina の拡大表示でポイント数を返すので、実際に描画するバッキングサイズを使う。
        let scale = screen.backingScaleFactor
        pixelWidth = Int((screen.frame.width * scale).rounded())
        pixelHeight = Int((screen.frame.height * scale).rounded())
        isMain = CGDisplayIsMain(displayID) != 0

        if let unmanaged = CGDisplayCreateUUIDFromDisplayID(displayID) {
            uuid = CFUUIDCreateString(nil, unmanaged.takeRetainedValue()) as String
        } else {
            uuid = nil
        }
    }

    /// 現在接続中の全ディスプレイ。メインディスプレイが先頭。
    static func connected() -> [DisplayInfo] {
        NSScreen.screens.compactMap(DisplayInfo.init(screen:))
    }

    /// この情報に対応する現在の `NSScreen`。切断済みなら nil。
    var screen: NSScreen? {
        NSScreen.screens.first { DisplayInfo(screen: $0)?.id == id }
    }

    /// メニュー表示用のラベル。
    var menuTitle: String {
        var title = "\(name)  \(pixelWidth)×\(pixelHeight)"
        if isMain { title += "  " + L("(Main)") }
        return title
    }
}

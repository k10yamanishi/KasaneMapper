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
    /// UUID の問い合わせが軽くないので、ディスプレイ構成が変わるまでキャッシュする。
    @MainActor
    static func connected() -> [DisplayInfo] {
        DisplayInfoCache.shared.connected()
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

/// `DisplayInfo.connected()` のキャッシュ。ディスプレイ構成の変化で無効化する。
@MainActor
final class DisplayInfoCache: NSObject {
    static let shared = DisplayInfoCache()
    private var cached: [DisplayInfo]?

    private override init() {
        super.init()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screensDidChange(_:)),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
    }

    func connected() -> [DisplayInfo] {
        if let cached { return cached }
        let list = NSScreen.screens.compactMap(DisplayInfo.init(screen:))
        cached = list
        return list
    }

    @objc private func screensDidChange(_ notification: Notification) {
        cached = nil
    }
}

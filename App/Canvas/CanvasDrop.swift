import AppKit

/// キャンバスへのドロップ。サイドバーの素材の行 (素材の ID の文字列) と、Finder からの動画 / 画像 / シェーダーのファイルを受ける。
@MainActor
enum CanvasDrop {
    static let types: [NSPasteboard.PasteboardType] = [.fileURL, .string]

    /// サイドバーからドラッグしてきた素材の ID。ライブラリに無ければ nil。
    static func sourceID(from info: NSDraggingInfo, in state: MappingState) -> UUID? {
        let pasteboard = info.draggingPasteboard
        let text = pasteboard.string(forType: .string)
            ?? (pasteboard.readObjects(forClasses: [NSString.self]) as? [String])?.first
        guard let text, let id = UUID(uuidString: text.trimmingCharacters(in: .whitespacesAndNewlines)), state.source(id: id) != nil else {
            return nil
        }
        return id
    }

    /// 読み込める素材のファイル。
    static func mediaURLs(from info: NSDraggingInfo) -> [URL] {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        let urls = info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL] ?? []
        return urls.filter(KasaneDocument.isImportable)
    }
}

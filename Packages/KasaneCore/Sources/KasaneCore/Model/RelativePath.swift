import Foundation

/// プロジェクトファイルからの相対パスでメディアを参照するための変換。
///
/// プロジェクトと同じフォルダ以下に置いた素材はフォルダごと移動しても追従する。
/// 共通の親がない (別ボリュームなど) 場合は絶対パスにフォールバックする。
public enum RelativePath {
    /// `url` を `base` (ディレクトリ) からの相対パスにする。
    public static func make(from url: URL, relativeTo base: URL) -> String {
        let target = url.standardizedFileURL.pathComponents
        let root = base.standardizedFileURL.pathComponents

        var common = 0
        while common < min(target.count, root.count), target[common] == root[common] {
            common += 1
        }
        // "/" しか共通でなければ別ツリーとみなして絶対パス
        guard common > 1 else { return url.standardizedFileURL.path }

        let ups = Array(repeating: "..", count: root.count - common)
        return (ups + target[common...]).joined(separator: "/")
    }

    /// `make` で作ったパスを `base` を基準に URL に戻す。絶対パスはそのまま返す。
    public static func resolve(_ path: String, relativeTo base: URL?) -> URL {
        if path.hasPrefix("/") {
            return URL(fileURLWithPath: path)
        }
        guard let base else {
            return URL(fileURLWithPath: path)
        }
        return base.appendingPathComponent(path).standardizedFileURL
    }
}

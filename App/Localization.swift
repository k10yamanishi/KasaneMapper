import Foundation

/// 文字列カタログ (Localizable.xcstrings) から現在の言語の文字列を引く。
/// AppKit 側の文字列に使う。SwiftUI の Text などは自動で引かれる。
@inline(__always)
func L(_ key: String.LocalizationValue) -> String {
    String(localized: key)
}

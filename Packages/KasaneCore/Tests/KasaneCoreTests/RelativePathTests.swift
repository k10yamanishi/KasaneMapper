import Foundation
import Testing
@testable import KasaneCore

@Suite("RelativePath")
struct RelativePathTests {
    let base = URL(fileURLWithPath: "/Users/me/Projects/Show", isDirectory: true)

    @Test("同じフォルダ以下は相対パスになる")
    func insideBase() {
        let url = URL(fileURLWithPath: "/Users/me/Projects/Show/media/clip.mp4")
        #expect(RelativePath.make(from: url, relativeTo: base) == "media/clip.mp4")
    }

    @Test("親をまたぐときは .. で表す")
    func sibling() {
        let url = URL(fileURLWithPath: "/Users/me/Projects/Library/loop.mov")
        #expect(RelativePath.make(from: url, relativeTo: base) == "../Library/loop.mov")
    }

    @Test("共通の親がなければ絶対パス")
    func otherVolume() {
        let url = URL(fileURLWithPath: "/Volumes/SSD/loop.mov")
        #expect(RelativePath.make(from: url, relativeTo: base) == "/Volumes/SSD/loop.mov")
    }

    @Test("往復すると元の URL に戻る")
    func roundTrip() {
        let urls = [
            "/Users/me/Projects/Show/media/clip.mp4",
            "/Users/me/Projects/Library/loop.mov",
            "/Volumes/SSD/loop.mov",
        ].map { URL(fileURLWithPath: $0) }
        for url in urls {
            let path = RelativePath.make(from: url, relativeTo: base)
            #expect(RelativePath.resolve(path, relativeTo: base).standardizedFileURL.path == url.standardizedFileURL.path)
        }
    }

    @Test("base が無ければ相対パスはカレント基準の URL になる")
    func noBase() {
        #expect(RelativePath.resolve("/abs/file.mov", relativeTo: nil).path == "/abs/file.mov")
    }
}

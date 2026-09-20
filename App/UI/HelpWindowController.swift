import AppKit
import WebKit

/// ヘルプ > Kasane Mapper の使い方。同梱の docs/USAGE.md を HTML にして表示する。
@MainActor
final class HelpWindowController: NSWindowController, WKNavigationDelegate {
    static let shared = HelpWindowController()

    private let webView = WKWebView()
    private var pendingHeading: String?

    private init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 760, height: 720),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = L("Kasane Mapper Help")
        window.center()
        super.init(window: window)
        windowFrameAutosaveName = "HelpWindow"
        webView.navigationDelegate = self
        window.contentView = webView
        reload()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    /// 指定した見出し (h2 の文字列) までスクロールして表示する。
    func show(scrollingTo heading: String? = nil) {
        pendingHeading = heading
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        if !webView.isLoading {
            scrollToPendingHeading()
        }
    }

    private func reload() {
        guard let url = Bundle.main.url(forResource: "USAGE", withExtension: "md"),
              let markdown = try? String(contentsOf: url, encoding: .utf8)
        else {
            webView.loadHTMLString("<p>USAGE.md not found</p>", baseURL: nil)
            return
        }
        webView.loadHTMLString(Self.html(fromMarkdown: markdown), baseURL: nil)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        scrollToPendingHeading()
    }

    private func scrollToPendingHeading() {
        guard let heading = pendingHeading else { return }
        pendingHeading = nil
        let escaped = heading.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "'", with: "\\'")
        let script = "(() => { const h = Array.from(document.querySelectorAll('h2')).find(e => e.textContent.trim().startsWith('\(escaped)')); if (h) h.scrollIntoView(); })();"
        webView.evaluateJavaScript(script)
    }

    // MARK: - Markdown → HTML (USAGE.md で使っている記法だけ)

    static func html(fromMarkdown markdown: String) -> String {
        var body = ""
        var listTag: String?
        var inTable = false
        var tableRowIndex = 0
        var inCode = false

        func closeList() {
            if let tag = listTag { body += "</\(tag)>\n"; listTag = nil }
        }
        func closeTable() {
            if inTable { body += "</table>\n"; inTable = false }
        }

        for rawLine in markdown.components(separatedBy: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("```") {
                closeList(); closeTable()
                body += inCode ? "</pre>\n" : "<pre>"
                inCode.toggle()
                continue
            }
            if inCode {
                body += escape(rawLine) + "\n"
                continue
            }
            if line.isEmpty {
                closeList(); closeTable()
                continue
            }
            if line.hasPrefix("|") {
                closeList()
                let cells = line.split(separator: "|", omittingEmptySubsequences: false).dropFirst().dropLast().map { $0.trimmingCharacters(in: .whitespaces) }
                if cells.allSatisfy({ $0.allSatisfy { $0 == "-" || $0 == ":" } && !$0.isEmpty }) { continue }
                if !inTable { body += "<table>\n"; inTable = true; tableRowIndex = 0 }
                let tag = tableRowIndex == 0 ? "th" : "td"
                body += "<tr>" + cells.map { "<\(tag)>\(inline($0))</\(tag)>" }.joined() + "</tr>\n"
                tableRowIndex += 1
                continue
            }
            closeTable()
            if line.hasPrefix("# ") {
                closeList(); body += "<h1>\(inline(String(line.dropFirst(2))))</h1>\n"
            } else if line.hasPrefix("## ") {
                closeList(); body += "<h2>\(inline(String(line.dropFirst(3))))</h2>\n"
            } else if line.hasPrefix("### ") {
                closeList(); body += "<h3>\(inline(String(line.dropFirst(4))))</h3>\n"
            } else if line.hasPrefix("- ") {
                if listTag != "ul" { closeList(); body += "<ul>\n"; listTag = "ul" }
                body += "<li>\(inline(String(line.dropFirst(2))))</li>\n"
            } else if let dot = line.firstIndex(of: "."), line[..<dot].allSatisfy(\.isNumber), !line[..<dot].isEmpty {
                if listTag != "ol" { closeList(); body += "<ol>\n"; listTag = "ol" }
                body += "<li>\(inline(String(line[line.index(after: dot)...]).trimmingCharacters(in: .whitespaces)))</li>\n"
            } else if listTag != nil, rawLine.hasPrefix("  ") {
                // リスト項目の続きの行
                body = body.replacingOccurrences(of: "</li>\n$", with: " \(inline(line))</li>\n", options: .regularExpression)
            } else {
                closeList(); body += "<p>\(inline(line))</p>\n"
            }
        }
        closeList(); closeTable()
        if inCode { body += "</pre>\n" }

        let css = """
        :root { color-scheme: light dark; }
        body { font: 14px -apple-system, "Hiragino Sans", sans-serif; line-height: 1.6; margin: 28px 36px; max-width: 760px; }
        h1 { font-size: 22px; } h2 { font-size: 18px; margin-top: 2em; border-bottom: 1px solid rgba(128,128,128,.35); padding-bottom: .2em; }
        h3 { font-size: 15px; }
        table { border-collapse: collapse; margin: .6em 0 1em; }
        th, td { border: 1px solid rgba(128,128,128,.35); padding: .35em .7em; text-align: left; vertical-align: top; }
        th { background: rgba(128,128,128,.12); }
        code, pre { font-family: ui-monospace, Menlo, monospace; font-size: 12.5px; }
        pre { background: rgba(128,128,128,.12); padding: .8em 1em; border-radius: 6px; overflow-x: auto; }
        li { margin: .2em 0; }
        """
        return "<!doctype html><html><head><meta charset=\"utf-8\"><style>\(css)</style></head><body>\(body)</body></html>"
    }

    private static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    /// インライン記法: `code`、**強調**。
    private static func inline(_ text: String) -> String {
        var html = escape(text)
        html = html.replacingOccurrences(of: "`([^`]+)`", with: "<code>$1</code>", options: .regularExpression)
        html = html.replacingOccurrences(of: "\\*\\*([^*]+)\\*\\*", with: "<b>$1</b>", options: .regularExpression)
        return html
    }
}

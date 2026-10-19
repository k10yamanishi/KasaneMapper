#!/usr/bin/env swift
// ロゴの原稿 (Branding/) とアプリアイコン (App/AppIcon.icon) を作る。形と色はこのファイルにだけ書く。
// 絵柄: 点線の立方体 (投影先) に、最後の一面を四隅のつまみで合わせている途中。地は和紙、ダークモードは夜の紺。
// 横組みのロゴは、マークの右に「Kasane Mapper」(Zen Kaku Gothic New) と、その下に「かさね」(しっぽり明朝 B1) を置く。
//   scripts/make-logo.swift
// 座標は 100 × 100 の正方形で書き、SVG は 1024pt の大きさで書き出す (Icon Composer の層と同じ大きさ)。
// 字は Branding/Fonts/ の書体から Core Text で輪郭を取り出して path にするので、ロゴの SVG は書体なしで表示できる。
import AppKit

let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let brandingDir = root.appendingPathComponent("Branding")
let iconDir = root.appendingPathComponent("App/AppIcon.icon")

// MARK: - 色

struct Palette {
    let ground: String  // 地
    let target: String  // 投影先の点線
    let top: String     // 合わせ終わった上の面
    let left: String    // 合わせ終わった左の面
    let moving: String  // 合わせている途中の面
    let ink: String     // 格子とつまみの縁
    let letters: String // ワードマークの字。「かさね」は左の面と同じ紅
}

let washi = Palette(ground: "#F3EDE2", target: "#A89F91", top: "#2B3A67", left: "#D7003A", moving: "#F08300", ink: "#2B3A67",
                    letters: "#2B3A67")
let yoru = Palette(ground: "#14213D", target: "#7D8BAA", top: "#F4EDE4", left: "#D7003A", moving: "#F08300", ink: "#14213D",
                   letters: "#F4EDE4")

// MARK: - 形

typealias Point = (x: Double, y: Double)

let center: Point = (43.5, 45)  // 立方体の手前の頂点
let edge = 27.0
let halfWidth = edge * cos(.pi / 6)
let halfHeight = edge / 2
let top: Point = (center.x, center.y - edge)
let upperRight: Point = (center.x + halfWidth, center.y - halfHeight)
let lowerRight: Point = (center.x + halfWidth, center.y + halfHeight)
let bottom: Point = (center.x, center.y + edge)
let lowerLeft: Point = (center.x - halfWidth, center.y + halfHeight)
let upperLeft: Point = (center.x - halfWidth, center.y - halfHeight)

let topFace = [top, upperRight, center, upperLeft]
let leftFace = [upperLeft, center, bottom, lowerLeft]
let targetFace = [center, upperRight, lowerRight, bottom]
// 合わせている途中の面 (左上、右上、右下、左下)。投影先から右下へずれ、少し歪んでいる
let movingFace: [Point] = [(50.5, 50), (74.5, 36), (76.5, 65), (51.5, 79)]

let faceGap = 0.8  // 面と面のすき間の半分
let handleRadius = 3.4
let lineWidth = 1.4

func lerp(_ a: Point, _ b: Point, _ t: Double) -> Point {
    (a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t)
}

/// 凸多角形の各辺を内側へ d だけ平行移動し、隣り合う辺の交点を新しい頂点にする。
func inset(_ polygon: [Point], by d: Double) -> [Point] {
    let n = polygon.count
    let area = (0..<n).reduce(0.0) { sum, i in
        let a = polygon[i], b = polygon[(i + 1) % n]
        return sum + a.x * b.y - b.x * a.y
    }
    let side: Double = area > 0 ? 1 : -1
    let lines: [(origin: Point, direction: Point)] = (0..<n).map { i in
        let a = polygon[i], b = polygon[(i + 1) % n]
        let dx = b.x - a.x, dy = b.y - a.y
        let length = (dx * dx + dy * dy).squareRoot()
        let normal: Point = (-dy / length * side, dx / length * side)
        return ((a.x + normal.x * d, a.y + normal.y * d), (dx, dy))
    }
    return (0..<n).map { i in
        let l1 = lines[(i + n - 1) % n], l2 = lines[i]
        let cross = l1.direction.x * l2.direction.y - l1.direction.y * l2.direction.x
        let wx = l2.origin.x - l1.origin.x, wy = l2.origin.y - l1.origin.y
        let t = (wx * l2.direction.y - wy * l2.direction.x) / cross
        return (l1.origin.x + l1.direction.x * t, l1.origin.y + l1.direction.y * t)
    }
}

/// マークの絵が占める範囲 (つまみの縁まで)。横組みでは、これの高さを基準に字の大きさを決める。
let markBounds: CGRect = {
    let corners = inset(topFace, by: faceGap) + inset(leftFace, by: faceGap) + targetFace
    let r = handleRadius + lineWidth / 2
    let xs = corners.map(\.x) + movingFace.flatMap { [$0.x - r, $0.x + r] }
    let ys = corners.map(\.y) + movingFace.flatMap { [$0.y - r, $0.y + r] }
    return CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
}()

// MARK: - 文字

// 書体は Branding/Fonts/ に、使う字だけに絞って置いてある (OFL。作り方は Branding/Fonts/README.md)
let fontsDir = brandingDir.appendingPathComponent("Fonts")
let wordText = "Kasane Mapper"
let subText = "かさね"
let wordSize = markBounds.height * 0.5   // 「Kasane Mapper」の字の大きさ
let wordGap = markBounds.height * 0.24   // マークの右端から K の左端まで
let subSize = markBounds.height * 0.2    // 「かさね」の字の大きさ
let subTracking = subSize * 0.42         // 「かさね」の字間
let subDrop = wordSize * 0.68            // 「Kasane Mapper」の基準線から「かさね」の基準線まで

func font(_ file: String, size: Double) -> CTFont {
    let url = fontsDir.appendingPathComponent(file)
    guard let descriptor = (CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor])?.first
    else { fatalError("書体が読めない: \(url.path)") }
    return CTFontCreateWithFontDescriptor(descriptor, size, nil)
}

/// 文字列を一行に組んで字の輪郭を返す。原点は基準線の左端で、y は下向き (SVG と同じ)。
func outline(_ text: String, font: CTFont, tracking: Double = 0) -> CGPath {
    var attributes: [NSAttributedString.Key: Any] = [.init(kCTFontAttributeName as String): font]
    if tracking != 0 { attributes[.init(kCTTrackingAttributeName as String)] = tracking }
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
    let path = CGMutablePath()
    for run in CTLineGetGlyphRuns(line) as! [CTRun] {
        let runFont = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName] as! CTFont
        let count = CTRunGetGlyphCount(run)
        var glyphs = [CGGlyph](repeating: 0, count: count)
        var positions = [CGPoint](repeating: .zero, count: count)
        CTRunGetGlyphs(run, CFRange(), &glyphs)
        CTRunGetPositions(run, CFRange(), &positions)
        for (glyph, position) in zip(glyphs, positions) {
            var flip = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: position.x, ty: -position.y)
            if let glyphPath = CTFontCreatePathForGlyph(runFont, glyph, &flip) { path.addPath(glyphPath) }
        }
    }
    return path
}

func moved(_ path: CGPath, x: Double, y: Double) -> CGPath {
    var transform = CGAffineTransform(translationX: x, y: y)
    return path.copy(using: &transform)!
}

/// 「Kasane Mapper」と、その下の「かさね」。左端 (字の輪郭の左端) を x = 0、二行の上下の真ん中を y = 0 に置く。
let letterPaths: (word: CGPath, sub: CGPath) = {
    let word = outline(wordText, font: font("ZenKakuGothicNew-Bold-Subset.ttf", size: wordSize))
    let sub = outline(subText, font: font("ShipporiMinchoB1-Bold-Subset.ttf", size: subSize), tracking: subTracking)
    let wordBox = word.boundingBoxOfPath
    let subBox = sub.boundingBoxOfPath
    let top = wordBox.minY, bottom = subDrop + subBox.maxY
    let middle = (top + bottom) / 2
    return (moved(word, x: -wordBox.minX, y: -middle), moved(sub, x: -subBox.minX, y: subDrop - middle))
}()

// MARK: - SVG

func number(_ v: Double) -> String {
    var s = String(format: "%.2f", v)
    while s.hasSuffix("0") { s.removeLast() }
    if s.hasSuffix(".") { s.removeLast() }
    return s
}

func points(_ polygon: [Point]) -> String {
    polygon.map { "\(number($0.x)),\(number($0.y))" }.joined(separator: " ")
}

func line(_ a: Point, _ b: Point) -> String {
    "<line x1=\"\(number(a.x))\" y1=\"\(number(a.y))\" x2=\"\(number(b.x))\" y2=\"\(number(b.y))\"/>"
}

/// 絵柄を奥から順に、層ごとに描く。アイコンではこの単位で Icon Composer の層にする。
func layers(_ p: Palette) -> [(name: String, svg: String)] {
    let gridLines = [1.0 / 3, 2.0 / 3].flatMap { t in
        [line(lerp(movingFace[0], movingFace[1], t), lerp(movingFace[3], movingFace[2], t)),
         line(lerp(movingFace[0], movingFace[3], t), lerp(movingFace[1], movingFace[2], t))]
    }
    let handles = movingFace.map { "<circle cx=\"\(number($0.x))\" cy=\"\(number($0.y))\" r=\"\(number(handleRadius))\"/>" }
    return [
        ("target", "<polygon points=\"\(points(targetFace))\" fill=\"none\" stroke=\"\(p.target)\" stroke-width=\"1\" stroke-dasharray=\"2 2\"/>"),
        ("top", "<polygon points=\"\(points(inset(topFace, by: faceGap)))\" fill=\"\(p.top)\"/>"),
        ("left", "<polygon points=\"\(points(inset(leftFace, by: faceGap)))\" fill=\"\(p.left)\"/>"),
        ("face", "<polygon points=\"\(points(movingFace))\" fill=\"\(p.moving)\"/>"),
        ("grid", "<g stroke=\"\(p.ink)\" stroke-opacity=\"0.35\" stroke-width=\"0.8\">\(gridLines.joined())</g>"),
        ("outline", "<polygon points=\"\(points(movingFace))\" fill=\"none\" stroke=\"#FFFFFF\" stroke-width=\"\(number(lineWidth))\" stroke-linejoin=\"round\"/>"),
        ("handles", "<g fill=\"#FFFFFF\" stroke=\"\(p.ink)\" stroke-width=\"\(number(lineWidth))\">\(handles.joined())</g>"),
    ]
}

func document(_ body: String, ground: String? = nil) -> String {
    let background = ground.map { "<rect width=\"100\" height=\"100\" rx=\"22.4\" fill=\"\($0)\"/>" } ?? ""
    return "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"1024\" height=\"1024\" viewBox=\"0 0 100 100\">\(background)\(body)</svg>\n"
}

func pathData(_ path: CGPath) -> String {
    func xy(_ p: CGPoint) -> String { "\(number(p.x)),\(number(p.y))" }
    var d = ""
    path.applyWithBlock { element in
        let p = element.pointee.points
        switch element.pointee.type {
        case .moveToPoint: d += "M" + xy(p[0])
        case .addLineToPoint: d += "L" + xy(p[0])
        case .addQuadCurveToPoint: d += "Q" + xy(p[0]) + " " + xy(p[1])
        case .addCurveToPoint: d += "C" + xy(p[0]) + " " + xy(p[1]) + " " + xy(p[2])
        case .closeSubpath: d += "Z"
        @unknown default: break
        }
    }
    return d
}

/// 字の輪郭を (x, y) へ動かして描く。「Kasane Mapper」は字の色、「かさね」は紅。
func lettering(_ p: Palette, at x: Double, _ y: Double) -> String {
    "<path d=\"\(pathData(moved(letterPaths.word, x: x, y: y)))\" fill=\"\(p.letters)\"/>"
        + "<path d=\"\(pathData(moved(letterPaths.sub, x: x, y: y)))\" fill=\"\(p.left)\"/>"
}

func letteringBounds(at x: Double, _ y: Double) -> CGRect {
    letterPaths.word.boundingBoxOfPath.union(letterPaths.sub.boundingBoxOfPath).offsetBy(dx: x, dy: y)
}

/// 横組みとワードマークの SVG。地は透明で、絵の範囲を 1 だけ広げて整数にそろえた枠にする。1 単位を 4pt で書く。
let lockupScale = 4.0

func document(_ body: String, around bounds: CGRect) -> (svg: String, size: CGSize) {
    let box = bounds.insetBy(dx: -1, dy: -1).integral
    let size = CGSize(width: box.width * lockupScale, height: box.height * lockupScale)
    let viewBox = [box.minX, box.minY, box.width, box.height].map { number($0) }.joined(separator: " ")
    return ("<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"\(number(size.width))\" height=\"\(number(size.height))\" viewBox=\"\(viewBox)\">\(body)</svg>\n", size)
}

func write(_ text: String, to url: URL) throws {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try text.write(to: url, atomically: true, encoding: .utf8)
    print("wrote \(url.path.replacingOccurrences(of: root.path + "/", with: ""))")
}

func renderPNG(_ svg: URL, to png: URL, width: Int, height: Int) throws {
    guard let image = NSImage(contentsOf: svg),
          let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
                                     samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                     bytesPerRow: 0, bitsPerPixel: 0)
    else { throw CocoaError(.fileReadCorruptFile) }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    image.draw(in: NSRect(x: 0, y: 0, width: width, height: height))
    NSGraphicsContext.restoreGraphicsState()
    try rep.representation(using: .png, properties: [:])!.write(to: png)
    print("wrote \(png.path.replacingOccurrences(of: root.path + "/", with: ""))")
}

// MARK: - Icon Composer

func iconColor(_ hex: String) -> String {
    let v = Int(hex.dropFirst(), radix: 16)!
    let c = [(v >> 16) & 0xFF, (v >> 8) & 0xFF, v & 0xFF].map { String(format: "%.5f", Double($0) / 255) }
    return "extended-srgb:\(c.joined(separator: ",")),1.00000"
}

func darkFill(_ hex: String) -> [[String: Any]] {
    [["appearance": "dark", "value": ["solid": iconColor(hex)]]]
}

func iconLayer(_ name: String, dark: String? = nil) -> [String: Any] {
    var layer: [String: Any] = ["name": name, "image-name": "\(name).svg"]
    if let dark { layer["fill-specializations"] = darkFill(dark) }
    return layer
}

func iconGroup(_ name: String, _ layers: [[String: Any]]) -> [String: Any] {
    ["name": name, "layers": layers, "shadow": ["kind": "neutral", "opacity": 0.5], "specular": true,
     "translucency": ["enabled": false, "value": 0.5]]
}

// MARK: - 書き出し

let washiLayers = layers(washi)
try write(document(washiLayers.map(\.svg).joined(), ground: washi.ground), to: brandingDir.appendingPathComponent("kasane-mark.svg"))
try write(document(layers(yoru).map(\.svg).joined(), ground: yoru.ground), to: brandingDir.appendingPathComponent("kasane-mark-dark.svg"))
try write(document(washiLayers.map(\.svg).joined()), to: brandingDir.appendingPathComponent("kasane-symbol.svg"))
try renderPNG(brandingDir.appendingPathComponent("kasane-mark.svg"), to: brandingDir.appendingPathComponent("kasane-mark.png"), width: 1024, height: 1024)

// 字だけ (ワードマーク) と、マークの右に字を置いた横組み。字は二行の真ん中をマークの真ん中にそろえる。PNG は 2 倍の画素で描く
let letteringOrigin = (x: markBounds.maxX + wordGap, y: markBounds.midY)
for (palette, suffix) in [(washi, ""), (yoru, "-dark")] {
    let wordmark = document(lettering(palette, at: 0, 0), around: letteringBounds(at: 0, 0))
    try write(wordmark.svg, to: brandingDir.appendingPathComponent("kasane-wordmark\(suffix).svg"))
    let logo = document(layers(palette).map(\.svg).joined() + lettering(palette, at: letteringOrigin.x, letteringOrigin.y),
                        around: markBounds.union(letteringBounds(at: letteringOrigin.x, letteringOrigin.y)))
    let logoURL = brandingDir.appendingPathComponent("kasane-logo\(suffix).svg")
    try write(logo.svg, to: logoURL)
    try renderPNG(logoURL, to: brandingDir.appendingPathComponent("kasane-logo\(suffix).png"),
                  width: Int(logo.size.width) * 2, height: Int(logo.size.height) * 2)
}

// アイコンの層。icon.json の並びは手前から奥
let assetsDir = iconDir.appendingPathComponent("Assets")
try? FileManager.default.removeItem(at: assetsDir)
for layer in washiLayers {
    try write(document(layer.svg), to: assetsDir.appendingPathComponent("\(layer.name).svg"))
}
// 地は "fill" に書くとダークの指定が無視されるので、通常用とダーク用を両方 specializations に並べる
let icon: [String: Any] = [
    "fill-specializations": [["value": ["solid": iconColor(washi.ground)]]] + darkFill(yoru.ground),
    "groups": [
        iconGroup("Moving face", [iconLayer("handles"), iconLayer("outline"), iconLayer("grid"), iconLayer("face")]),
        iconGroup("Cube", [iconLayer("top", dark: yoru.top), iconLayer("left")]),
        iconGroup("Target", [iconLayer("target", dark: yoru.target)]),
    ],
    "supported-platforms": ["squares": ["macOS"]],
]
let json = try JSONSerialization.data(withJSONObject: icon, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
try write(String(decoding: json, as: UTF8.self) + "\n", to: iconDir.appendingPathComponent("icon.json"))

// Icon Composer の描画 (Liquid Glass 込み) を見本として書き出す
let ictool = URL(fileURLWithPath: "/Applications/Xcode.app/Contents/Applications/Icon Composer.app/Contents/Executables/ictool")
if FileManager.default.isExecutableFile(atPath: ictool.path) {
    for (rendition, file) in [("Default", "app-icon.png"), ("Dark", "app-icon-dark.png")] {
        let process = Process()
        process.executableURL = ictool
        process.arguments = [iconDir.path, "--export-image", "--output-file", brandingDir.appendingPathComponent(file).path,
                             "--platform", "macOS", "--rendition", rendition, "--width", "1024", "--height", "1024", "--scale", "1"]
        process.standardOutput = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        print(process.terminationStatus == 0 ? "wrote Branding/\(file)" : "ictool failed (\(rendition))")
    }
} else {
    print("Icon Composer が見つからないので Branding/app-icon*.png は作り直していない")
}

#!/usr/bin/env swift
// ロゴの原稿 (Branding/) とアプリアイコン (App/AppIcon.icon) を作る。形と色はこのファイルにだけ書く。
// 絵柄: 点線の立方体 (投影先) に、最後の一面を四隅のつまみで合わせている途中。地は和紙、ダークモードは夜の紺。
//   scripts/make-logo.swift
// 座標は 100 × 100 の正方形で書き、SVG は 1024pt の大きさで書き出す (Icon Composer の層と同じ大きさ)。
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
}

let washi = Palette(ground: "#F3EDE2", target: "#A89F91", top: "#2B3A67", left: "#D7003A", moving: "#F08300", ink: "#2B3A67")
let yoru = Palette(ground: "#14213D", target: "#7D8BAA", top: "#F4EDE4", left: "#D7003A", moving: "#F08300", ink: "#14213D")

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

func write(_ text: String, to url: URL) throws {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try text.write(to: url, atomically: true, encoding: .utf8)
    print("wrote \(url.path.replacingOccurrences(of: root.path + "/", with: ""))")
}

func renderPNG(_ svg: URL, to png: URL, pixels: Int) throws {
    guard let image = NSImage(contentsOf: svg),
          let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                                     samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                     bytesPerRow: 0, bitsPerPixel: 0)
    else { throw CocoaError(.fileReadCorruptFile) }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    image.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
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
try renderPNG(brandingDir.appendingPathComponent("kasane-mark.svg"), to: brandingDir.appendingPathComponent("kasane-mark.png"), pixels: 1024)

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

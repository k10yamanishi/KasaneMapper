import AppKit
import CoreGraphics
import ImageIO
import Metal
import UniformTypeIdentifiers

// 同梱のプリセット (Fixtures/Shaders/*.fs) の見本画像を Fixtures/Shaders/Thumbnails/<名前>.jpg に描く。
// scripts/render-preset-thumbnails.sh から KasaneCore の Shader/*.swift と一緒にコンパイルして使う。
//
// 使い方: main <Shaders フォルダ> <エフェクトの入力にする画像> [名前...]
// 時間を 1/30 秒ずつ進めて SECONDS 秒目の絵を描く (PERSISTENT のバッファも積もるように)。
// 音声の入力には合成した音 (バスドラム、和音、高い音、雑音) を、アプリと同じく ISFAudio で画像にして渡す。

struct Frame { var time: Float; var timeDelta: Float; var size: SIMD2<Float>; var frameIndex: Int32; var passIndex: Int32; var date: SIMD4<Float> }

let width = 320, height = 180
let seconds = 2.5
let arguments = CommandLine.arguments
let folder = URL(fileURLWithPath: arguments[1])
let inputImageURL = URL(fileURLWithPath: arguments[2])
let only = Set(arguments.dropFirst(3))
let outputFolder = folder.appendingPathComponent("Thumbnails")
try FileManager.default.createDirectory(at: outputFolder, withIntermediateDirectories: true)

guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { fatalError("Metal が使えない") }

func makeTexture(_ w: Int, _ h: Int, _ format: MTLPixelFormat = .bgra8Unorm) -> MTLTexture {
    let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: w, height: h, mipmapped: false)
    descriptor.usage = [.shaderRead, .renderTarget]
    descriptor.storageMode = .shared
    return device.makeTexture(descriptor: descriptor)!
}

func loadTexture(_ url: URL) -> MTLTexture {
    let source = CGImageSourceCreateWithURL(url as CFURL, nil)!
    let image = CGImageSourceCreateImageAtIndex(source, 0, nil)!
    var data = [UInt8](repeating: 0, count: image.width * image.height * 4)
    let context = CGContext(data: &data, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                            space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
    context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    let texture = makeTexture(image.width, image.height)
    texture.replace(region: MTLRegionMake2D(0, 0, image.width, image.height), mipmapLevel: 0, withBytes: data, bytesPerRow: image.width * 4)
    return texture
}

/// `time` 秒までの合成した音の直近 `ISFAudio.historyLength` サンプル (48 kHz)。
func syntheticSound(at time: Float) -> [Float] {
    let rate: Float = 48000
    let count = ISFAudio.historyLength
    return (0..<count).map { index in
        let t = time - Float(count - index) / rate
        let beat = max(t, 0).truncatingRemainder(dividingBy: 0.5)
        let kick = sin(2 * .pi * 60 * t) * exp(-beat * 12) * 0.6
        let chord = (sin(2 * .pi * 220 * t) + sin(2 * .pi * 277 * t) + sin(2 * .pi * 330 * t)) * 0.08
        let high = sin(2 * .pi * 3000 * t) * 0.02
        // 高い音域も少し動くよう、決まった並びの雑音を混ぜる
        let sampleIndex = Int(t * rate)
        let noise = Float((sampleIndex &* 1103515245 &+ 12345) & 0xFFFF) / 65535 - 0.5
        return kick + chord + high + noise * 0.08
    }
}

/// 音声の入力の画像 (横がサンプル / 周波数、1 行)。アプリと同じく r16Float を rrrr で読む。
func audioTexture(for input: ISFShader.Input, at time: Float) -> MTLTexture {
    let width = ISFAudio.width(of: input)
    let samples = syntheticSound(at: time)
    let row = input.kind == .audioFFT ? ISFAudio.spectrum(samples, width: width) : ISFAudio.waveform(samples, width: width)
    let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r16Float, width: width, height: 1, mipmapped: false)
    descriptor.usage = .shaderRead
    descriptor.storageMode = .shared
    descriptor.swizzle = MTLTextureSwizzleChannels(red: .red, green: .red, blue: .red, alpha: .red)
    let texture = device.makeTexture(descriptor: descriptor)!
    let halves = row.map { Float16($0) }
    halves.withUnsafeBytes { texture.replace(region: MTLRegionMake2D(0, 0, width, 1), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: width * 2) }
    return texture
}

let inputTexture = loadTexture(inputImageURL)
let empty = makeTexture(1, 1)
var failed = false

let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
    .filter { $0.pathExtension == "fs" }
    .filter { only.isEmpty || only.contains($0.deletingPathExtension().lastPathComponent) }
    .sorted { $0.lastPathComponent < $1.lastPathComponent }

for file in files {
    let name = file.deletingPathExtension().lastPathComponent
    do {
        let vertexFile = file.deletingPathExtension().appendingPathExtension("vs")
        let vertexSource = FileManager.default.fileExists(atPath: vertexFile.path) ? try String(contentsOf: vertexFile, encoding: .utf8) : nil
        let shader = try ISFShader(source: String(contentsOf: file, encoding: .utf8), vertexSource: vertexSource)
        let imported = shader.importedImages.map { loadTexture(file.deletingLastPathComponent().appendingPathComponent($0.path)) }
        let library = try device.makeLibrary(source: ISFMetalTranslator.metalSource(for: shader), options: nil)
        var pipelines: [MTLPixelFormat: MTLRenderPipelineState] = [:]
        for format in [MTLPixelFormat.bgra8Unorm, .rgba16Float] {
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: ISFMetalTranslator.vertexFunctionName)
            descriptor.fragmentFunction = library.makeFunction(name: ISFMetalTranslator.fragmentFunctionName)
            descriptor.colorAttachments[0].pixelFormat = format
            pipelines[format] = try device.makeRenderPipelineState(descriptor: descriptor)
        }
        let values = shader.packedValues([:])
        let output = makeTexture(width, height)
        var targets: [String: (front: MTLTexture, back: MTLTexture)] = [:]
        for pass in shader.passes {
            guard let target = pass.target, targets[target] == nil else { continue }
            let size = shader.size(of: pass, renderWidth: width, renderHeight: height)
            let format: MTLPixelFormat = pass.isFloat ? .rgba16Float : .bgra8Unorm
            targets[target] = (makeTexture(size.width, size.height, format), makeTexture(size.width, size.height, format))
        }
        let passes = shader.passes.isEmpty ? [ISFShader.Pass()] : shader.passes
        var result = output
        for frameIndex in 0...Int(seconds * 30) {
            let commandBuffer = queue.makeCommandBuffer()!
            let inputTextures = shader.inputs.filter(\.kind.isTexture).map { input in
                input.kind == .image ? inputTexture : audioTexture(for: input, at: Float(frameIndex) / 30)
            }
            for (passIndex, pass) in passes.enumerated() {
                let destination = pass.target.map { targets[$0]!.back } ?? output
                let descriptor = MTLRenderPassDescriptor()
                descriptor.colorAttachments[0].texture = destination
                descriptor.colorAttachments[0].loadAction = .dontCare
                descriptor.colorAttachments[0].storeAction = .store
                let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: descriptor)!
                var frame = Frame(time: Float(frameIndex) / 30, timeDelta: 1.0 / 30,
                                  size: SIMD2(Float(destination.width), Float(destination.height)),
                                  frameIndex: Int32(frameIndex), passIndex: Int32(passIndex), date: SIMD4(2026, 1, 1, 43200))
                let buffer = values.isEmpty ? [Float(0)] : values
                encoder.setRenderPipelineState(pipelines[destination.pixelFormat]!)
                encoder.setFragmentBytes(&frame, length: MemoryLayout<Frame>.stride, index: 0)
                buffer.withUnsafeBytes { encoder.setFragmentBytes($0.baseAddress!, length: $0.count, index: 1) }
                let textures = inputTextures + imported + shader.targetNames.map { targets[$0]?.front ?? empty }
                if !textures.isEmpty { encoder.setFragmentTextures(textures, range: 0..<textures.count) }
                if shader.vertexBody != nil {
                    encoder.setVertexBytes(&frame, length: MemoryLayout<Frame>.stride, index: 0)
                    buffer.withUnsafeBytes { encoder.setVertexBytes($0.baseAddress!, length: $0.count, index: 1) }
                    if !textures.isEmpty { encoder.setVertexTextures(textures, range: 0..<textures.count) }
                }
                encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
                encoder.endEncoding()
                if let target = pass.target, let pair = targets[target] { targets[target] = (pair.back, pair.front) }
            }
            result = passes.last?.target.flatMap { targets[$0]?.front } ?? output
            commandBuffer.commit()
            commandBuffer.waitUntilCompleted()
        }
        // 最後のパスが浮動小数のバッファなら、出力 (8 ビット) の方を使う
        let final = result.pixelFormat == .bgra8Unorm && result.width == width ? result : output
        var data = [UInt8](repeating: 0, count: width * height * 4)
        final.getBytes(&data, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        let context = CGContext(data: &data, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
        let url = outputFolder.appendingPathComponent(name + ".jpg")
        let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, context.makeImage()!, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        CGImageDestinationFinalize(destination)
        print("✓ \(name)")
    } catch {
        failed = true
        FileHandle.standardError.write("✗ \(name): \(error)\n".data(using: .utf8)!)
    }
}
exit(failed ? 1 : 0)

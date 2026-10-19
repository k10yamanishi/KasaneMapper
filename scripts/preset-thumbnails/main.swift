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

struct Frame { var time: Float; var timeDelta: Float; var size: SIMD2<Float>; var frameIndex: Int32; var passIndex: Int32 }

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
        let shader = try ISFShader(source: String(contentsOf: file, encoding: .utf8))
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
            for (passIndex, pass) in passes.enumerated() {
                let destination = pass.target.map { targets[$0]!.back } ?? output
                let descriptor = MTLRenderPassDescriptor()
                descriptor.colorAttachments[0].texture = destination
                descriptor.colorAttachments[0].loadAction = .dontCare
                descriptor.colorAttachments[0].storeAction = .store
                let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: descriptor)!
                var frame = Frame(time: Float(frameIndex) / 30, timeDelta: 1.0 / 30,
                                  size: SIMD2(Float(destination.width), Float(destination.height)),
                                  frameIndex: Int32(frameIndex), passIndex: Int32(passIndex))
                let buffer = values.isEmpty ? [Float(0)] : values
                encoder.setRenderPipelineState(pipelines[destination.pixelFormat]!)
                encoder.setFragmentBytes(&frame, length: MemoryLayout<Frame>.stride, index: 0)
                buffer.withUnsafeBytes { encoder.setFragmentBytes($0.baseAddress!, length: $0.count, index: 1) }
                let textures = shader.inputs.filter { $0.kind == .image }.map { _ in inputTexture } + shader.targetNames.map { targets[$0]?.front ?? empty }
                if !textures.isEmpty { encoder.setFragmentTextures(textures, range: 0..<textures.count) }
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

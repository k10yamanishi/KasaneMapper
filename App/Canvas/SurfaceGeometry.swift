import Metal
import KasaneCore

/// サーフェスの頂点データを決める要素。これが変わったときだけ頂点を作り直す。
struct SurfaceGeometryKey: Equatable {
    var shape: SurfaceShape
    var inputCrop: Quad
    var isFlippedVertically: Bool
}

/// GPU に渡す頂点バッファ。四隅の面は 4 頂点のストリップ、メッシュと頂点の面は分割した三角形のインデックス付き。
///
/// ドラッグ中は毎イベント頂点が変わるので、バッファは新規確保せずに 3 つを順番に使い回す
/// (前のフレームを GPU が読んでいる最中に CPU が書き換えないため)。
final class SurfaceGeometry {
    private(set) var key: SurfaceGeometryKey
    private var vertexBuffers: [MTLBuffer]
    private var slot = 0
    private(set) var vertexCount: Int
    private(set) var indexBuffer: MTLBuffer?
    private(set) var indexCount: Int

    var vertexBuffer: MTLBuffer { vertexBuffers[slot] }

    fileprivate init(key: SurfaceGeometryKey, vertexBuffers: [MTLBuffer], vertexCount: Int, indexBuffer: MTLBuffer?, indexCount: Int) {
        self.key = key
        self.vertexBuffers = vertexBuffers
        self.vertexCount = vertexCount
        self.indexBuffer = indexBuffer
        self.indexCount = indexCount
    }

    /// 頂点数が同じなら次のスロットに書き込む。違えば作り直しを頼む (nil)。
    fileprivate func update(key: SurfaceGeometryKey, vertices: [QuadVertex]) -> Bool {
        guard vertices.count == vertexCount else { return false }
        slot = (slot + 1) % vertexBuffers.count
        vertices.withUnsafeBytes { bytes in
            vertexBuffers[slot].contents().copyMemory(from: bytes.baseAddress!, byteCount: bytes.count)
        }
        self.key = key
        return true
    }
}

enum SurfaceGeometryBuilder {
    /// メッシュの各セルをいくつに分けるか。
    static let meshSubdivisions = 6
    /// 頂点の面 (三角形、六角形) の、重心から辺までを何段に分けるか。
    static let polygonSubdivisions = 8
    private static let ringSize = 3

    /// `existing` があり頂点数が変わらなければ、その場で更新して返す。
    static func build(key: SurfaceGeometryKey, device: MTLDevice, reusing existing: SurfaceGeometry?) -> SurfaceGeometry? {
        let (vertices, indices) = makeVertices(key: key)
        if let existing, indices.count == existing.indexCount, existing.update(key: key, vertices: vertices) {
            return existing
        }
        var buffers: [MTLBuffer] = []
        for _ in 0..<ringSize {
            guard let buffer = makeBuffer(vertices, device: device) else { return nil }
            buffers.append(buffer)
        }
        var indexBuffer: MTLBuffer?
        if !indices.isEmpty {
            guard let buffer = makeBuffer(indices, device: device) else { return nil }
            indexBuffer = buffer
        }
        return SurfaceGeometry(key: key, vertexBuffers: buffers, vertexCount: vertices.count, indexBuffer: indexBuffer, indexCount: indices.count)
    }

    private static func makeVertices(key: SurfaceGeometryKey) -> ([QuadVertex], [UInt32]) {
        switch key.shape {
        case .quad(let quad):
            let texcoords = Homography.homogeneousTextureCoordinates(
                outputQuad: quad, inputCrop: key.inputCrop, flippedVertically: key.isFlippedVertically
            )
            let params = Homography.homogeneousTextureCoordinates(outputQuad: quad, inputCrop: .unitSquare)
            let corners = quad.corners
            // triangleStrip 用の順序: p0, p1, p3, p2
            let vertices = [0, 1, 3, 2].map { i -> QuadVertex in
                let p = corners[i], t = texcoords[i], m = params[i]
                return QuadVertex(
                    position: SIMD2(Float(p.x), Float(p.y)),
                    texcoord: SIMD3(Float(t.x), Float(t.y), Float(t.z)),
                    paramcoord: SIMD3(Float(m.x), Float(m.y), Float(m.z))
                )
            }
            return (vertices, [])

        case .mesh(let mesh):
            let tessellation = mesh.tessellate(subdivisions: meshSubdivisions)
            let toCrop = Homography.squareToQuad(key.inputCrop)
            var vertices: [QuadVertex] = []
            vertices.reserveCapacity(tessellation.positions.count)
            for (position, param) in zip(tessellation.positions, tessellation.params) {
                var t = toCrop.applyHomogeneous(param)
                if key.isFlippedVertically {
                    t.y = t.z - t.y
                }
                vertices.append(QuadVertex(
                    position: SIMD2(Float(position.x), Float(position.y)),
                    texcoord: SIMD3(Float(t.x), Float(t.y), Float(t.z)),
                    paramcoord: SIMD3(Float(param.x), Float(param.y), 1)
                ))
            }
            return (vertices, tessellation.indices)

        case .polygon(let polygon):
            let tessellation = polygon.tessellate(subdivisions: polygonSubdivisions)
            let toCrop = Homography.squareToQuad(key.inputCrop)
            var vertices: [QuadVertex] = []
            vertices.reserveCapacity(tessellation.positions.count)
            for ((position, param), weight) in zip(zip(tessellation.positions, tessellation.params), tessellation.weights) {
                // 重みを掛けた同次座標で渡すと、三角形の中でも射影変換の分は遠近どおりに補間される
                var t = toCrop.applyHomogeneous(param)
                if key.isFlippedVertically {
                    t.y = t.z - t.y
                }
                t *= weight
                vertices.append(QuadVertex(
                    position: SIMD2(Float(position.x), Float(position.y)),
                    texcoord: SIMD3(Float(t.x), Float(t.y), Float(t.z)),
                    paramcoord: SIMD3(Float(param.x * weight), Float(param.y * weight), Float(weight))
                ))
            }
            return (vertices, tessellation.indices)
        }
    }

    private static func makeBuffer<T>(_ array: [T], device: MTLDevice) -> MTLBuffer? {
        array.withUnsafeBytes { bytes in
            device.makeBuffer(bytes: bytes.baseAddress!, length: bytes.count, options: [.storageModeShared])
        }
    }
}

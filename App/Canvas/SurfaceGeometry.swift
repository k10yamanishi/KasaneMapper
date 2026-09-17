import Metal
import KasaneCore

/// サーフェスの頂点データを決める要素。これが変わったときだけバッファを作り直す。
struct SurfaceGeometryKey: Equatable {
    var shape: SurfaceShape
    var inputCrop: Quad
    var isFlippedVertically: Bool
}

/// GPU に渡す頂点バッファ。四隅の面は 4 頂点のストリップ、メッシュは分割した三角形のインデックス付き。
struct SurfaceGeometry {
    let key: SurfaceGeometryKey
    let vertexBuffer: MTLBuffer
    let vertexCount: Int
    let indexBuffer: MTLBuffer?
    let indexCount: Int
}

enum SurfaceGeometryBuilder {
    /// メッシュの各セルをいくつに分けるか。
    static let meshSubdivisions = 6

    static func build(key: SurfaceGeometryKey, device: MTLDevice) -> SurfaceGeometry? {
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
            guard let buffer = makeBuffer(vertices, device: device) else { return nil }
            return SurfaceGeometry(key: key, vertexBuffer: buffer, vertexCount: vertices.count, indexBuffer: nil, indexCount: 0)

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
            guard let buffer = makeBuffer(vertices, device: device),
                  let indexBuffer = makeBuffer(tessellation.indices, device: device)
            else { return nil }
            return SurfaceGeometry(
                key: key,
                vertexBuffer: buffer,
                vertexCount: vertices.count,
                indexBuffer: indexBuffer,
                indexCount: tessellation.indices.count
            )
        }
    }

    private static func makeBuffer<T>(_ array: [T], device: MTLDevice) -> MTLBuffer? {
        array.withUnsafeBytes { bytes in
            device.makeBuffer(bytes: bytes.baseAddress!, length: bytes.count, options: [.storageModeShared])
        }
    }
}

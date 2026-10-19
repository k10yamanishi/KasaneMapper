import KasaneCore

/// 面の外周・格子線・ハンドル (出力 NDC)。エディタの OUTPUT ペインと出力ウィンドウのオーバーレイで共用する。
enum SurfaceOutline {
    /// 外周や格子線を曲線として描くときの 1 セルあたりの分割数。
    static let samplesPerCell = 6

    /// ドラッグできる点。四隅、メッシュの制御点、「辺を曲げる」なら外周の制御点だけ、三角形や六角形なら頂点。
    static func handles(of shape: SurfaceShape) -> [SIMD2<Double>] {
        switch shape {
        case .quad(let quad): return quad.corners
        case .mesh(let mesh): return mesh.boundaryOnly ? mesh.boundaryIndices.map { mesh.points[$0] } : mesh.points
        case .polygon(let polygon): return polygon.points
        }
    }

    /// 四隅 (0 左上、1 右上、2 右下、3 左下) にあたるハンドルの添字。メッシュなら四隅の制御点、頂点の面なら 0 番から順に頂点。範囲外なら nil。
    static func cornerHandleIndex(of shape: SurfaceShape, corner: Int) -> Int? {
        guard (0..<4).contains(corner) else { return nil }
        switch shape {
        case .quad:
            return corner
        case .mesh(let mesh):
            let last = mesh.columns * mesh.rows - 1
            let point = [0, mesh.columns - 1, last, last - (mesh.columns - 1)][corner]
            return mesh.boundaryOnly ? mesh.boundaryIndices.firstIndex(of: point) : point
        case .polygon(let polygon):
            return polygon.points.indices.contains(corner) ? corner : nil
        }
    }

    /// ハンドルを動かす操作の名前 (取り消しメニューに出る)。
    static func moveActionName(for shape: SurfaceShape) -> String {
        switch shape {
        case .quad: return L("Move Corner")
        case .mesh: return L("Move Mesh Point")
        case .polygon: return L("Move Vertex")
        }
    }

    /// 矢印キーでハンドルを動かす操作の名前。
    static func nudgeActionName(for shape: SurfaceShape) -> String {
        switch shape {
        case .quad: return L("Nudge Corner")
        case .mesh: return L("Nudge Mesh Point")
        case .polygon: return L("Nudge Vertex")
        }
    }

    /// ハンドルを 1 つ動かした形。「辺を曲げる」では内側の点を外周から決め直す。
    static func shape(_ shape: SurfaceShape, movingHandle index: Int, to point: SIMD2<Double>) -> SurfaceShape {
        switch shape {
        case .quad(var quad):
            guard quad.corners.indices.contains(index) else { return shape }
            quad[index] = point
            return .quad(quad)
        case .mesh(var mesh):
            if mesh.boundaryOnly {
                let indices = mesh.boundaryIndices
                guard indices.indices.contains(index) else { return shape }
                mesh.points[indices[index]] = point
                mesh.fillInteriorFromBoundary()
            } else {
                guard mesh.points.indices.contains(index) else { return shape }
                mesh.points[index] = point
            }
            return .mesh(mesh)
        case .polygon(var polygon):
            guard polygon.points.indices.contains(index) else { return shape }
            polygon.points[index] = point
            return .polygon(polygon)
        }
    }

    /// 面の外周 (閉じた折れ線)。メッシュは曲線を細かく追う。
    static func outline(of shape: SurfaceShape) -> [SIMD2<Double>] {
        switch shape {
        case .quad(let quad):
            return quad.corners
        case .polygon(let polygon):
            return polygon.points
        case .mesh(let mesh):
            var points: [SIMD2<Double>] = []
            let n = (mesh.columns - 1) * samplesPerCell
            let m = (mesh.rows - 1) * samplesPerCell
            for i in 0..<n { points.append(mesh.evaluate(u: Double(i) / Double(n), v: 0)) }
            for i in 0..<m { points.append(mesh.evaluate(u: 1, v: Double(i) / Double(m))) }
            for i in 0..<n { points.append(mesh.evaluate(u: 1 - Double(i) / Double(n), v: 1)) }
            for i in 0..<m { points.append(mesh.evaluate(u: 0, v: 1 - Double(i) / Double(m))) }
            return points
        }
    }

    /// メッシュの格子線 (制御点の行と列を通る曲線)。
    static func gridLines(of mesh: MeshWarp) -> [[SIMD2<Double>]] {
        var lines: [[SIMD2<Double>]] = []
        let n = (mesh.columns - 1) * samplesPerCell
        let m = (mesh.rows - 1) * samplesPerCell
        for r in 1..<(mesh.rows - 1) {
            let v = Double(r) / Double(mesh.rows - 1)
            lines.append((0...n).map { mesh.evaluate(u: Double($0) / Double(n), v: v) })
        }
        for c in 1..<(mesh.columns - 1) {
            let u = Double(c) / Double(mesh.columns - 1)
            lines.append((0...m).map { mesh.evaluate(u: u, v: Double($0) / Double(m)) })
        }
        return lines
    }
}

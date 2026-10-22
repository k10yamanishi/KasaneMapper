import AppKit
import AVFoundation
import KasaneCore
import UniformTypeIdentifiers

/// `.kasane` 書類。JSON (`MappingProject`) として保存する。
///
/// メディアは書類からの相対パスで参照する。Undo と変更フラグは NSDocument の仕組みに載せる。
@MainActor
final class KasaneDocument: NSDocument {
    static let projectType = "com.kasanemapper.project"

    let state: MappingState
    let outputManager: OutputManager
    /// SwiftUI 用の監視オブジェクト。
    let observation: StateObservation

    private var isLoading = false
    private var loadWarnings: [String] = []
    private var pendingOutputs: [OutputDisplay]?
    /// 保存先。`writeSafely` の中でだけ有効で、相対パスの基準に使う。
    private var pendingSaveURL: URL?

    override init() {
        let services = AppServices.shared!
        state = MappingState(testPattern: services.testPatternSource)
        outputManager = OutputManager(state: state, renderer: services.renderer)
        observation = StateObservation(state: state, outputs: outputManager)
        super.init()

        state.undoManager = undoManager
        state.onNonUndoableChange = { [weak self] in
            guard let self, !self.isLoading else { return }
            self.updateChangeCount(.changeDone)
        }
        outputManager.onChange = { [weak self] in
            guard let self else { return }
            self.observation.outputsDidChange()
            if !self.isLoading {
                self.updateChangeCount(.changeDone)
            }
        }
    }

    /// 自動保存。クラッシュや電源落ちで作業を失わないように。保存済みの書類はその場に、未保存の書類は自動保存の場所に書かれる。
    override class var autosavesInPlace: Bool { true }

    // MARK: - Windows

    override func makeWindowControllers() {
        addWindowController(MainWindowController(document: self))
        // 出力ウィンドウはメインウィンドウが用意できてから開く。復元は変更扱いにしない
        if let outputs = pendingOutputs {
            pendingOutputs = nil
            isLoading = true
            outputManager.restore(outputs)
            isLoading = false
        }
        showLoadWarningsIfNeeded()
    }

    override func close() {
        outputManager.shutDown()
        state.stopAllSources()
        super.close()
    }

    // MARK: - Reading & writing
    //
    // NSDocument はこれらを nonisolated で宣言している (非同期保存に備えるため)。
    // このアプリは同期保存だけを使うので、実際にはメインスレッドで呼ばれる。
    // そのため中身は MainActor.assumeIsolated で書類の状態に触る。

    override nonisolated func read(from url: URL, ofType typeName: String) throws {
        let data = try Data(contentsOf: url)
        let project = try MappingProject.decode(json: data)
        MainActor.assumeIsolated {
            applyLoadedProject(project, from: url)
        }
    }

    private func applyLoadedProject(_ project: MappingProject, from url: URL) {
        isLoading = true
        defer { isLoading = false }

        loadWarnings = ProjectSnapshot.apply(
            project,
            to: state,
            relativeTo: url.deletingLastPathComponent(),
            services: AppServices.shared
        )

        if windowControllers.isEmpty {
            pendingOutputs = project.outputs
        } else {
            // Revert のときはウィンドウが既にあるのでその場で復元する
            outputManager.restore(project.outputs)
            showLoadWarningsIfNeeded()
        }
    }

    /// 保存パネルでは拡張子を見せる。NSDocument の既定だと `.kasane` に「拡張子を非表示」の印が付き、
    /// Finder でも名前だけになって何の書類かわかりにくい (USB で別の Mac に渡すときなど)。
    override func prepareSavePanel(_ savePanel: NSSavePanel) -> Bool {
        savePanel.isExtensionHidden = false
        return super.prepareSavePanel(savePanel)
    }

    override nonisolated func writeSafely(to url: URL, ofType typeName: String, for saveOperation: NSDocument.SaveOperationType) throws {
        MainActor.assumeIsolated { pendingSaveURL = url }
        defer { MainActor.assumeIsolated { pendingSaveURL = nil } }
        try super.writeSafely(to: url, ofType: typeName, for: saveOperation)
    }

    override nonisolated func write(to url: URL, ofType typeName: String) throws {
        let data = try MainActor.assumeIsolated { try projectData(savingTo: url) }
        try data.write(to: url, options: .atomic)
    }

    /// NSDocument は一時ファイルに書いてから置き換えるので、相対パスの基準は本来の保存先にする。
    private func projectData(savingTo temporaryURL: URL) throws -> Data {
        let destination = pendingSaveURL ?? fileURL ?? temporaryURL
        let project = ProjectSnapshot.makeProject(
            name: destination.deletingPathExtension().lastPathComponent,
            state: state,
            outputs: outputManager,
            relativeTo: destination.deletingLastPathComponent()
        )
        return try project.encodedJSON()
    }

    // MARK: - Multi projector (出力 > プロジェクターを横に並べる…)

    /// つながっている出力を名前順に左から並べたものとして、重なりの比率からエッジブレンドの幅と、1 本の素材を分けて貼る面を一括で作る。
    @objc func arrangeProjectors(_ sender: Any?) {
        guard let window = windowControllers.first?.window else { return }
        let outputs = outputManager.savedOutputs.filter { outputManager.isConnected($0) }
        guard outputs.count >= 2 else {
            let alert = NSAlert()
            alert.messageText = L("Two or more connected outputs are needed")
            alert.informativeText = L("Turn on each projector from the menu at the right of the Output pane header, then try again.")
            alert.beginSheetModal(for: window)
            return
        }
        let alert = NSAlert()
        alert.messageText = L("Arrange Projectors Side by Side")
        alert.informativeText = String(
            format: L("Order (left to right): %@\n\nRename outputs to change the order. Each output gets an edge blend as wide as the overlap, and a surface that shows its slice of the selected surface's source."),
            outputs.map(\.name).joined(separator: " → ")
        )
        let field = NSTextField(string: "15")
        field.alignment = .right
        field.widthAnchor.constraint(equalToConstant: 60).isActive = true
        let label = NSTextField(labelWithString: L("Overlap (% of one projector's width)"))
        let stack = NSStackView(views: [label, field])
        stack.orientation = .horizontal
        stack.spacing = 8
        stack.frame = NSRect(x: 0, y: 0, width: 360, height: 24)
        alert.accessoryView = stack
        alert.addButton(withTitle: L("Arrange"))
        alert.addButton(withTitle: L("Cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let overlap = min(max((ArithmeticExpression.evaluate(field.stringValue) ?? 15) / 100, 0), 0.45)

        let count = outputs.count
        let total = Double(count) - Double(count - 1) * overlap
        let sourceID = state.selectedSurface?.sourceID ?? state.testPatternSourceID
        for (index, output) in outputs.enumerated() {
            outputManager.updateOutput(id: output.id) { o in
                o.edgeBlend.left = index > 0 ? overlap : 0
                o.edgeBlend.right = index < count - 1 ? overlap : 0
            }
        }
        state.performGrouped(actionName: L("Arrange Projectors")) {
            for (index, output) in outputs.enumerated() {
                let x0 = Double(index) * (1 - overlap) / total
                let x1 = x0 + 1 / total
                let surface = Surface(
                    name: output.name,
                    sourceID: sourceID,
                    outputID: output.id,
                    shape: .quad(MappingState.fullStage),
                    inputCrop: Quad(p0: [x0, 0], p1: [x1, 0], p2: [x1, 1], p3: [x0, 1])
                )
                state.insert(surface, at: state.surfaces.count, actionName: L("Arrange Projectors"))
            }
        }
    }

    // MARK: - Templates (ファイル > テンプレートから新規)

    enum Template: String, CaseIterable {
        case box, cube, panels, stage, circle, pillar, arch

        var title: String {
            switch self {
            case .box: return L("Box (2 Faces)")
            case .cube: return L("Cube Corner (3 Faces)")
            case .panels: return L("Three Panels")
            case .stage: return L("Wall and Floor")
            case .circle: return L("Round Object (Plate, Ball)")
            case .pillar: return L("Pillar (Mesh)")
            case .arch: return L("Arch (Curved Edges)")
            }
        }
    }

    /// 新しい書類の中身をテンプレートで置き換える。学生が「箱」「柱」などのよくある形から始められるように。
    /// 座標は出力 NDC。16:9 の出力で見た目の形が崩れないよう、横は縦の 9/16 を掛けて置く。
    func apply(template: Template) {
        let pattern = state.testPatternSourceID
        let aspect = 16.0 / 9.0
        func quad(_ points: [SIMD2<Double>]) -> SurfaceShape {
            .quad(Quad(p0: points[0], p1: points[1], p2: points[2], p3: points[3]))
        }
        /// 縦横の比が等しい空間 (縦の NDC 単位) の点を NDC にする。
        func iso(_ x: Double, _ y: Double) -> SIMD2<Double> {
            SIMD2(x / aspect, y)
        }
        let surfaces: [Surface]
        switch template {
        case .box:
            surfaces = [
                Surface(name: L("Left Face"), sourceID: pattern, shape: quad([[-0.7, 0.6], [0, 0.45], [0, -0.45], [-0.7, -0.6]])),
                Surface(name: L("Right Face"), sourceID: pattern, shape: quad([[0, 0.45], [0.7, 0.6], [0.7, -0.6], [0, -0.45]])),
            ]
        case .cube:
            // 角から見た立方体: 中心から 6 方向に伸びる六角形を 3 枚のひし形に分ける
            let r = 0.75
            let c = cos(Double.pi / 6) * r
            let top = iso(0, r), upperRight = iso(c, r / 2), lowerRight = iso(c, -r / 2)
            let bottom = iso(0, -r), lowerLeft = iso(-c, -r / 2), upperLeft = iso(-c, r / 2), center = iso(0, 0)
            surfaces = [
                Surface(name: L("Top Face"), sourceID: pattern, shape: quad([upperLeft, top, upperRight, center])),
                Surface(name: L("Left Face"), sourceID: pattern, shape: quad([upperLeft, center, bottom, lowerLeft])),
                Surface(name: L("Right Face"), sourceID: pattern, shape: quad([center, upperRight, lowerRight, bottom])),
            ]
        case .panels:
            surfaces = [(-0.85, -0.32), (-0.26, 0.26), (0.32, 0.85)].enumerated().map { index, x in
                Surface(name: String(format: L("Panel %lld"), index + 1), sourceID: pattern, shape: quad([[x.0, 0.6], [x.1, 0.6], [x.1, -0.6], [x.0, -0.6]]))
            }
        case .stage:
            surfaces = [
                Surface(name: L("Wall"), sourceID: pattern, shape: quad([[-0.9, 0.85], [0.9, 0.85], [0.9, -0.15], [-0.9, -0.15]])),
                Surface(name: L("Floor"), sourceID: pattern, shape: quad([[-0.9, -0.15], [0.9, -0.15], [0.98, -0.9], [-0.98, -0.9]])),
            ]
        case .circle:
            let r = 0.6
            surfaces = [
                Surface(name: L("Round Object"), sourceID: pattern, shape: quad([iso(-r, r), iso(r, r), iso(r, -r), iso(-r, -r)]), clipShape: .ellipse),
            ]
        case .pillar:
            surfaces = [
                Surface(name: L("Pillar"), sourceID: pattern, shape: .mesh(MeshWarp.fromQuad(Quad(p0: [-0.35, 0.8], p1: [0.35, 0.8], p2: [0.35, -0.8], p3: [-0.35, -0.8]), columns: 5, rows: 3))),
            ]
        case .arch:
            // 上の辺を半円に近い形に持ち上げた「辺を曲げる」面
            var mesh = MeshWarp.fromQuad(Quad(p0: [-0.5, 0.35], p1: [0.5, 0.35], p2: [0.5, -0.8], p3: [-0.5, -0.8]), columns: 5, rows: 3)
            mesh.boundaryOnly = true
            for column in 1..<4 {
                let u = Double(column) / 4
                mesh.setPoint(mesh.point(row: 0, column: column) + SIMD2(0, 0.45 * sin(Double.pi * u)), row: 0, column: column)
            }
            mesh.fillInteriorFromBoundary()
            surfaces = [
                Surface(name: L("Arch"), sourceID: pattern, shape: .mesh(mesh)),
            ]
        }
        state.replaceSurfaces(surfaces)
    }

    // MARK: - Reference image (表示 > 参考画像)

    @objc func chooseReferenceImage(_ sender: Any?) {
        let panel = NSOpenPanel()
        panel.title = L("Choose Reference Image")
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try state.setReference(url: url, opacity: state.reference?.opacity ?? 0.5, isVisible: true)
        } catch {
            presentError(error)
        }
    }

    @objc func toggleReferenceImage(_ sender: Any?) {
        state.updateReference { $0.isVisible.toggle() }
    }

    /// representedObject に不透明度 (Double)。
    @objc func setReferenceOpacity(_ sender: NSMenuItem) {
        guard let opacity = sender.representedObject as? Double else { return }
        state.updateReference { $0.opacity = opacity; $0.isVisible = true }
    }

    @objc func clearReferenceImage(_ sender: Any?) {
        state.clearReference()
    }

    /// ファイル > 素材を書類のフォルダに集める。動画と静止画を書類の横の「<書類名> Media」へコピーし、そこを参照するようにする。
    /// 書類と素材をまとめて持ち運べるようにするため。ファイルのコピーは Undo できない。
    @objc func collectMedia(_ sender: Any?) {
        guard let window = windowControllers.first?.window else { return }
        guard let documentURL = fileURL else {
            let alert = NSAlert()
            alert.messageText = L("Save the document first")
            alert.informativeText = L("Media is collected into a folder next to the document, so the document needs a location.")
            alert.beginSheetModal(for: window)
            return
        }
        let folder = documentURL.deletingLastPathComponent()
            .appendingPathComponent(documentURL.deletingPathExtension().lastPathComponent + " Media", isDirectory: true)
        let fileManager = FileManager.default
        var copied = 0
        var failures: [String] = []
        do {
            try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            failures.append(error.localizedDescription)
        }
        if failures.isEmpty {
            for media in state.sources {
                guard let file = state.runtimeSource(for: media.id) as? FileBackedSource else { continue }
                let source = file.url.standardizedFileURL
                if source.path.hasPrefix(folder.standardizedFileURL.path + "/") { continue }
                // アプリ同梱のプリセットは builtin: で記録するので、写さなくても開ける
                if file is ShaderSource, ShaderSource.isBuiltin(source) { continue }
                var destination = folder.appendingPathComponent(source.lastPathComponent)
                var suffix = 2
                while fileManager.fileExists(atPath: destination.path), !fileManager.contentsEqual(atPath: source.path, andPath: destination.path) {
                    destination = folder.appendingPathComponent("\(source.deletingPathExtension().lastPathComponent) \(suffix).\(source.pathExtension)")
                    suffix += 1
                }
                do {
                    // シェーダーの .vs と IMPORTED の画像は、.fs からの位置を保って一緒に写す
                    let companions = try (file as? ShaderSource).map { try Self.companionCopies(of: $0, to: destination) } ?? []
                    for (from, to) in companions where !fileManager.fileExists(atPath: to.path) {
                        try fileManager.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
                        try fileManager.copyItem(at: from, to: to)
                    }
                    if !fileManager.fileExists(atPath: destination.path) {
                        try fileManager.copyItem(at: source, to: destination)
                    }
                    let runtime = try Self.makeFileRuntime(url: destination)
                    state.replaceRuntimeSource(id: media.id, with: runtime)
                    copied += 1
                } catch {
                    failures.append("\(source.lastPathComponent): \(error.localizedDescription)")
                }
            }
        }
        if copied > 0 {
            updateChangeCount(.changeDone)
        }
        let alert = NSAlert()
        alert.messageText = failures.isEmpty ? String(format: L("Collected %lld media files"), copied) : L("Some media could not be collected")
        alert.informativeText = failures.isEmpty ? folder.path : failures.joined(separator: "\n")
        alert.alertStyle = failures.isEmpty ? .informational : .warning
        alert.beginSheetModal(for: window)
    }

    /// シェーダーと一緒に写すファイル (元 → 先)。.vs は .fs の新しい名前に合わせ、IMPORTED の画像は .fs からの相対パスを保つ。
    /// 画像が .fs のフォルダより上にある (`../` で出る) ときや、同じ場所に別の中身のファイルがあるときは写せない。
    /// 写す先はまだ無いパスなので、`standardizedFileURL` で比べない (実在するパスだけ /private/tmp が /tmp になり、食い違う)。
    private static func companionCopies(of shader: ShaderSource, to destination: URL) throws -> [(URL, URL)] {
        let sourceFolder = shader.url.deletingLastPathComponent()
        let vertexName = shader.url.deletingPathExtension().appendingPathExtension("vs").lastPathComponent
        let fileManager = FileManager.default
        return try shader.companionPaths.map { path -> (URL, URL) in
            let from = sourceFolder.appendingPathComponent(path)
            if path == vertexName {
                return (from, destination.deletingPathExtension().appendingPathExtension("vs"))
            }
            guard let inside = folded(path) else {
                throw CocoaError(.fileWriteNoPermission, userInfo: [NSLocalizedDescriptionKey: String(format: L("The shader uses \"%@\", which is outside the shader's folder."), path)])
            }
            let to = destination.deletingLastPathComponent().appendingPathComponent(inside)
            if fileManager.fileExists(atPath: to.path), !fileManager.contentsEqual(atPath: from.path, andPath: to.path) {
                throw CocoaError(.fileWriteFileExists, userInfo: [NSLocalizedDescriptionKey: String(format: L("A different file named \"%@\" is already in the media folder."), inside)])
            }
            return (from, to)
        }
    }

    /// 相対パスの "." と ".." を文字の上で畳む。フォルダの外に出る (または絶対パス) なら nil。
    private static func folded(_ path: String) -> String? {
        guard !path.hasPrefix("/") else { return nil }
        var parts: [Substring] = []
        for part in path.split(separator: "/") where part != "." {
            if part == ".." {
                guard !parts.isEmpty else { return nil }
                parts.removeLast()
            } else {
                parts.append(part)
            }
        }
        return parts.isEmpty ? nil : parts.joined(separator: "/")
    }

    /// 拡張子と中身から、静止画 / HAP / 通常の動画 / シェーダーの実行時オブジェクトを作る。
    static func makeFileRuntime(url: URL) throws -> any TextureSource {
        let device = AppServices.shared.device
        if isShader(url) {
            return try ShaderSource(url: url, device: device, commandQueue: AppServices.shared.renderer.commandQueue)
        }
        if UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true {
            return try ImageSource(url: url, device: device)
        }
        if HapVideoSource.isHap(url: url) {
            return try HapVideoSource(url: url, device: device)
        }
        return try VideoSource(url: url, device: device)
    }

    private func showLoadWarningsIfNeeded() {
        guard !loadWarnings.isEmpty, let window = windowControllers.first?.window else { return }
        let alert = NSAlert()
        alert.messageText = L("Some content could not be loaded")
        alert.informativeText = loadWarnings.joined(separator: "\n")
        alert.alertStyle = .warning
        loadWarnings = []
        alert.beginSheetModal(for: window)
    }

    // MARK: - Sources

    /// 動画、静止画、シェーダーをライブラリに加えて、選択中のサーフェスに割り当てる。
    func loadMedia(url: URL) {
        do {
            let type = UTType(filenameExtension: url.pathExtension)
            if Self.isShader(url) {
                // エフェクトなら、選択中の面に今貼ってある素材を入力にする (差し替えた素材の上にかかる)
                try loadShader(url: url, effectInput: state.selectedSurface?.sourceID)
            } else if type?.conforms(to: .image) == true {
                let image = try ImageSource(url: url, device: AppServices.shared.device)
                state.addSourceAndAssign(ProjectSnapshot.media(for: image), runtime: image)
            } else if HapVideoSource.isHap(url: url) {
                let video = try HapVideoSource(url: url, device: AppServices.shared.device)
                state.addSourceAndAssign(MediaSource(name: video.displayName, kind: .video(path: url.path)), runtime: video)
            } else {
                let video = try VideoSource(url: url, device: AppServices.shared.device)
                state.addSourceAndAssign(ProjectSnapshot.media(for: video), runtime: video)
            }
        } catch {
            presentError(error)
        }
    }

    /// カメラをライブラリに加えて、選択中のサーフェスに割り当てる。
    func connectCamera(_ device: AVCaptureDevice) {
        Task { @MainActor in
            guard await CameraSource.requestAccess() else {
                presentError(CameraSourceError.notAuthorized)
                return
            }
            do {
                let camera = try CameraSource(device: device, metalDevice: AppServices.shared.device)
                state.addSourceAndAssign(
                    MediaSource(name: camera.displayName, kind: .camera(uniqueID: camera.uniqueID, name: camera.displayName)),
                    runtime: camera
                )
            } catch {
                presentError(error)
            }
        }
    }

    /// ISF シェーダー (.fs / .isf) の種類。拡張子から作るので、他のアプリが同じ拡張子を登録していればその種類になる。
    static let shaderTypes: [UTType] = ShaderSource.fileExtensions.compactMap { UTType(filenameExtension: $0) }
    static let importableTypes: [UTType] = [.movie, .image] + shaderTypes

    static func isShader(_ url: URL) -> Bool {
        ShaderSource.fileExtensions.contains(url.pathExtension.lowercased())
    }

    static func isImportable(_ url: URL) -> Bool {
        if isShader(url) { return true }
        guard let type = UTType(filenameExtension: url.pathExtension) else { return false }
        return [UTType.movie, .image].contains { type.conforms(to: $0) }
    }

    /// シェーダー素材を読み込んで選択中の面に貼る。エフェクトなら `effectInput` の素材を入力にする。素材の ID を返す。
    @discardableResult
    private func loadShader(url: URL, effectInput: UUID?) throws -> UUID {
        let shader = try ShaderSource(url: url, device: AppServices.shared.device, commandQueue: AppServices.shared.renderer.commandQueue)
        var media = ProjectSnapshot.media(for: shader)
        if let input = shader.shader.inputs.first(where: { $0.kind == .image }), let effectInput {
            media.shaderImageInputs[input.name] = effectInput
        }
        state.addSourceAndAssign(media, runtime: shader)
        return media.id
    }

    /// プリセット映像のウィンドウで試しに貼った記録。続けて別のプリセットを選んだときに、前のものと差し替えるために使う。
    struct PresetTrial {
        var surfaceID: UUID
        /// 試しに貼った素材
        var sourceID: UUID
        /// 試す前にその面に貼ってあった素材。エフェクトはこれにかける。
        var baseSourceID: UUID?
    }

    /// プリセット映像のウィンドウから、選択中の面にプリセットを貼る。
    /// 同じ面で続けて選んだときは前に試した素材と差し替え、どこにも使われなくなったら外す (試すたびに素材が増えないように)。
    /// エフェクトは試す前の素材にかける (エフェクトどうしが重ならないように)。
    func applyPreset(_ preset: ShaderPreset, after trial: PresetTrial?) -> PresetTrial? {
        guard let url = preset.url, let surface = state.selectedSurface else { return nil }
        let continuing = trial.flatMap { $0.surfaceID == surface.id && surface.sourceID == $0.sourceID ? $0 : nil }
        let base = continuing.map(\.baseSourceID) ?? surface.sourceID
        do {
            let id = try loadShader(url: url, effectInput: base)
            if let previous = continuing?.sourceID, previous != id {
                state.removeSource(id: previous)
            }
            return PresetTrial(surfaceID: surface.id, sourceID: id, baseSourceID: base)
        } catch {
            presentError(error)
            return trial
        }
    }

    /// 素材 > シェーダーの例。representedObject にアプリ同梱のファイル名。
    @objc func useShaderExample(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String, let folder = ShaderSource.builtinFolder else { return }
        loadMedia(url: folder.appendingPathComponent(name))
    }

    func connectSyphon(serverDescription: [String: Any]) {
        guard let source = SyphonSource(serverDescription: serverDescription, device: AppServices.shared.device) else {
            let alert = NSAlert()
            alert.messageText = L("Could not connect to the Syphon server")
            alert.informativeText = SyphonSource.displayName(for: serverDescription)
            alert.alertStyle = .warning
            if let window = windowControllers.first?.window {
                alert.beginSheetModal(for: window)
            } else {
                alert.runModal()
            }
            return
        }
        state.addSourceAndAssign(ProjectSnapshot.media(for: source), runtime: source)
    }

    // MARK: - Actions (responder chain)

    @objc func importMedia(_ sender: Any?) {
        let panel = NSOpenPanel()
        panel.title = L("Import Media")
        panel.allowedContentTypes = Self.importableTypes
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        if panel.runModal() == .OK {
            for url in panel.urls {
                loadMedia(url: url)
            }
        }
    }

    /// 素材 > 内蔵の素材。representedObject に GeneratorKind の rawValue。
    @objc func useGenerator(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let kind = GeneratorKind(rawValue: raw) else { return }
        do {
            let source = try GeneratorSource(kind: kind, renderer: AppServices.shared.generatorRenderer)
            state.addSourceAndAssign(ProjectSnapshot.media(for: source), runtime: source)
        } catch {
            presentError(error)
        }
    }

    /// サーフェス > 出力全体のマスク面を追加。黒い面を手前に置き、隠したい範囲を多角形で描く。
    @objc func addMaskSurface(_ sender: Any?) {
        do {
            let media: MediaSource
            if let existing = state.sources.first(where: { if case .generator(.black) = $0.kind { return true } else { return false } }) {
                media = existing
            } else {
                let source = try GeneratorSource(kind: .black, renderer: AppServices.shared.generatorRenderer)
                media = ProjectSnapshot.media(for: source)
                state.addSource(media, runtime: source)
            }
            state.addMaskSurface(sourceID: media.id)
        } catch {
            presentError(error)
        }
    }

    @objc func useTestPattern(_ sender: Any?) {
        guard let id = state.testPatternSourceID else { return }
        state.assignSource(id, toSelectedSurface: ())
    }

    @objc func togglePlayback(_ sender: Any?) {
        state.togglePlayback()
    }

    @objc func toggleFlip(_ sender: Any?) {
        state.updateSelectedSurface(actionName: L("Flip Vertically")) { $0.isFlippedVertically.toggle() }
    }

    @objc func addSurface(_ sender: Any?) {
        state.addSurface()
    }

    /// 追加できる面の形。サイドバーの「+」とメニューで共通。
    enum SurfaceShapeChoice: String, CaseIterable {
        case rectangle, triangle, circle, hexagon, polygon, curve

        var title: String {
            switch self {
            case .rectangle: return L("Rectangle")
            case .triangle: return L("Triangle")
            case .circle: return L("Circle")
            case .hexagon: return L("Hexagon")
            case .polygon: return L("Polygon (Drag Points)")
            case .curve: return L("Curve (Drag Points)")
            }
        }

        @MainActor
        func add(to state: MappingState) {
            switch self {
            case .rectangle: state.addSurface()
            // 三角形と六角形は頂点で形を決める (頂点を動かすと素材も沿って伸びる)
            case .triangle: state.addSurface(vertices: ClipShape.triangle.outline)
            case .circle: state.addSurface(clipShape: .ellipse)
            case .hexagon: state.addSurface(vertices: ClipShape.hexagon.outline)
            // 点を動かして自由な形にする (輪郭は面の最初のマスク)
            case .polygon: state.addSurface(outline: .regularPolygon(sides: 5))
            case .curve: state.addSurface(outline: .regularPolygon(sides: 6, isSmooth: true))
            }
        }
    }

    /// サーフェス > 図形を追加。representedObject に SurfaceShapeChoice の rawValue。
    @objc func addShapedSurface(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let shape = SurfaceShapeChoice(rawValue: raw) else { return }
        shape.add(to: state)
    }

    /// Delete キー (サーフェス > サーフェスを削除)。サイドバーで素材を選んでいるときは、面ではなくその素材をライブラリから外す。
    @objc func deleteSurface(_ sender: Any?) {
        if let id = focusedLibrarySourceID {
            state.removeSource(id: id)
            return
        }
        state.removeSelectedSurfaces()
    }

    /// サイドバーにフォーカスがあり、素材の一覧で素材を選んでいれば、その素材。
    private var focusedLibrarySourceID: UUID? {
        guard let id = state.selectedLibrarySourceID,
              (windowControllers.first as? MainWindowController)?.isSidebarFocused == true
        else { return nil }
        return id
    }

    /// 素材 > 未使用の素材をすべて外す。
    @objc func removeUnusedSources(_ sender: Any?) {
        state.removeUnusedSources()
    }

    @objc func duplicateSurface(_ sender: Any?) {
        state.duplicateSelectedSurface()
    }

    @objc func toggleLock(_ sender: Any?) {
        guard let surface = state.selectedSurface else { return }
        state.updateSelectedSurface(actionName: surface.isLocked ? L("Unlock Surface") : L("Lock Surface")) { $0.isLocked.toggle() }
    }

    @objc func bringSurfaceForward(_ sender: Any?) {
        guard let id = state.selectedSurfaceID, let index = state.index(of: id) else { return }
        state.move(surfaceID: id, to: index + 1)
    }

    @objc func sendSurfaceBackward(_ sender: Any?) {
        guard let id = state.selectedSurfaceID, let index = state.index(of: id) else { return }
        state.move(surfaceID: id, to: index - 1)
    }

    @objc func closeAllOutputs(_ sender: Any?) {
        outputManager.closeAll()
    }

    /// 出力 > ブラックアウト。全出力を黒にする。
    @objc func toggleBlackout(_ sender: Any?) {
        state.isBlackedOut.toggle()
    }

    /// 出力 > 位置合わせパターンを表示。割り当てを保ったまま全面をテストパターンにする。
    @objc func toggleAlignmentPattern(_ sender: Any?) {
        state.showsAlignmentPattern.toggle()
    }

    /// 出力 > 出力にコントロールを表示。
    @objc func toggleControlsInOutput(_ sender: Any?) {
        state.showsControlsInOutput.toggle()
    }

    @objc func toggleSyphonOutput(_ sender: Any?) {
        outputManager.documentName = displayName
        outputManager.publishesSyphon.toggle()
    }

    /// サーフェス > ブレンド のサブメニュー。representedObject に BlendMode の rawValue。
    @objc func setBlendMode(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let mode = BlendMode(rawValue: raw) else { return }
        state.updateSelectedSurface(actionName: L("Change Blend Mode")) { $0.blendMode = mode }
    }

    /// サーフェス > 90° 回転。出力ペインの枠と同じ縦横比で回す。
    @objc func rotateLeft(_ sender: Any?) {
        state.rotateSelectedSurfaces(byDegrees: 90, aspect: outputManager.aspectRatio(of: state.editingOutputID))
    }

    @objc func rotateRight(_ sender: Any?) {
        state.rotateSelectedSurfaces(byDegrees: -90, aspect: outputManager.aspectRatio(of: state.editingOutputID))
    }

    @objc func convertToMesh(_ sender: Any?) {
        state.convertSelectedToMesh()
    }

    @objc func convertToCurvedEdges(_ sender: Any?) {
        state.convertSelectedToCurvedEdges()
    }

    @objc func convertToQuad(_ sender: Any?) {
        state.convertSelectedToQuad()
    }

    /// マスク編集モードの切り替え。マスクが無ければ新しいマスクを描き始める。
    @objc func toggleMaskEditing(_ sender: Any?) {
        if state.activeMaskIndex != nil {
            state.endMaskEditing()
        } else if let surface = state.selectedSurface, !surface.masks.isEmpty {
            state.beginMaskEditing(maskIndex: 0)
        } else {
            state.beginNewMask()
        }
    }

    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        let selected = state.selectedSurface
        switch item.action {
        case #selector(toggleFlip(_:)):
            (item as? NSMenuItem)?.state = (selected?.isFlippedVertically ?? false) ? .on : .off
            return selected != nil
        case #selector(useTestPattern(_:)), #selector(useGenerator(_:)), #selector(useShaderExample(_:)):
            return selected != nil
        case #selector(setBlendMode(_:)):
            if let menuItem = item as? NSMenuItem, let raw = menuItem.representedObject as? String {
                menuItem.state = selected?.blendMode.rawValue == raw ? .on : .off
            }
            return selected != nil
        case #selector(convertToMesh(_:)):
            if case .mesh(let mesh) = selected?.shape { return mesh.boundaryOnly }
            return selected.map { !$0.shape.isPolygon } ?? false
        case #selector(convertToCurvedEdges(_:)):
            if case .mesh(let mesh) = selected?.shape { return !mesh.boundaryOnly }
            return selected.map { !$0.shape.isPolygon } ?? false
        case #selector(convertToQuad(_:)):
            if case .mesh = selected?.shape { return true }
            return false
        case #selector(toggleMaskEditing(_:)):
            (item as? NSMenuItem)?.state = state.activeMaskIndex != nil ? .on : .off
            return selected != nil
        case #selector(deleteSurface(_:)):
            // 素材を選んでいるときは、同じ Delete キーで素材を外す項目になる
            if let id = focusedLibrarySourceID {
                (item as? NSMenuItem)?.title = L("Remove from Library")
                return state.canRemoveSource(id)
            }
            (item as? NSMenuItem)?.title = L("Delete Surface")
            return selected != nil && state.surfaces.count > 1
        case #selector(removeUnusedSources(_:)):
            return state.hasRemovableSources
        case #selector(duplicateSurface(_:)):
            return selected != nil
        case #selector(rotateLeft(_:)), #selector(rotateRight(_:)):
            return state.selectedSurfaces.contains { !$0.isLocked }
        case #selector(toggleLock(_:)):
            (item as? NSMenuItem)?.state = (selected?.isLocked ?? false) ? .on : .off
            return selected != nil
        case #selector(bringSurfaceForward(_:)):
            guard let id = selected?.id, let index = state.index(of: id) else { return false }
            return index < state.surfaces.count - 1
        case #selector(sendSurfaceBackward(_:)):
            guard let id = selected?.id, let index = state.index(of: id) else { return false }
            return index > 0
        case #selector(closeAllOutputs(_:)):
            return outputManager.hasOutputs
        case #selector(toggleBlackout(_:)):
            (item as? NSMenuItem)?.state = state.isBlackedOut ? .on : .off
            return true
        case #selector(toggleAlignmentPattern(_:)):
            (item as? NSMenuItem)?.state = state.showsAlignmentPattern ? .on : .off
            return true
        case #selector(toggleReferenceImage(_:)):
            (item as? NSMenuItem)?.state = (state.reference?.isVisible ?? false) ? .on : .off
            return state.reference != nil
        case #selector(setReferenceOpacity(_:)):
            if let menuItem = item as? NSMenuItem, let opacity = menuItem.representedObject as? Double {
                menuItem.state = state.reference.map { abs($0.opacity - opacity) < 0.01 } ?? false ? .on : .off
            }
            return state.reference != nil
        case #selector(clearReferenceImage(_:)):
            return state.reference != nil
        case #selector(toggleControlsInOutput(_:)):
            (item as? NSMenuItem)?.state = state.showsControlsInOutput ? .on : .off
            return true
        case #selector(toggleSyphonOutput(_:)):
            (item as? NSMenuItem)?.state = outputManager.publishesSyphon ? .on : .off
            return true
        case #selector(togglePlayback(_:)):
            return state.isLive || state.isPlaybackPaused
        default:
            return super.validateUserInterfaceItem(item)
        }
    }
}

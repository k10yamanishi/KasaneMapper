import AppKit
import SwiftUI
import KasaneCore

/// 右インスペクタ。選択中のサーフェスの属性を編集する。
struct InspectorView: View {
    let observation: StateObservation

    @State private var nameDraft = ""
    @State private var audioDevices: [AudioDevice] = []

    private var state: MappingState { observation.state }

    var body: some View {
        let _ = observation.revision
        if let surface = state.selectedSurface {
            Form {
                if let outputID = state.editingOutputID, let output = observation.outputs.output(id: outputID) {
                    Section("Editing Output: \(output.name)") {
                        OutputNameField(outputs: observation.outputs, output: output)
                        EdgeBlendSlider(title: "Brightness", outputs: observation.outputs, output: output, keyPath: \.brightness, range: 0...1)
                        EdgeBlendSlider(title: "Left", outputs: observation.outputs, output: output, keyPath: \.edgeBlend.left, range: 0...0.5)
                        EdgeBlendSlider(title: "Right", outputs: observation.outputs, output: output, keyPath: \.edgeBlend.right, range: 0...0.5)
                        EdgeBlendSlider(title: "Top", outputs: observation.outputs, output: output, keyPath: \.edgeBlend.top, range: 0...0.5)
                        EdgeBlendSlider(title: "Bottom", outputs: observation.outputs, output: output, keyPath: \.edgeBlend.bottom, range: 0...0.5)
                        EdgeBlendSlider(title: "Blend Gamma", outputs: observation.outputs, output: output, keyPath: \.edgeBlend.gamma, range: 1...3)
                        EdgeBlendSlider(title: "Blend Curve", outputs: observation.outputs, output: output, keyPath: \.edgeBlend.power, range: 1...4)
                        Text("Edge blend darkens the edges of this output so overlapping projectors match.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("Surface") {
                    if state.selectedSurfaceIDs.count > 1 {
                        Text(String(format: L("%lld surfaces selected. Moving, nudging and deleting apply to all of them; the settings below are for the primary one."), state.selectedSurfaceIDs.count))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    TextField("Name", text: $nameDraft)
                        .onSubmit { commitName() }
                        .onAppear { nameDraft = surface.name }
                        .onChange(of: surface.id) { _, _ in nameDraft = surface.name }

                    Toggle("Visible", isOn: Binding(
                        get: { surface.isVisible },
                        set: { value in
                            state.updateSelectedSurface(actionName: value ? "Show Surface" : "Hide Surface") { $0.isVisible = value }
                        }
                    ))

                    Toggle("Locked", isOn: Binding(
                        get: { surface.isLocked },
                        set: { value in
                            state.updateSelectedSurface(actionName: value ? L("Lock Surface") : L("Unlock Surface")) { $0.isLocked = value }
                        }
                    ))

                    Picker("Output", selection: Binding(
                        get: { surface.outputID },
                        set: { id in
                            state.updateSelectedSurface(actionName: L("Assign Output")) { $0.outputID = id }
                        }
                    )) {
                        Text("All Outputs").tag(Optional<UUID>.none)
                        ForEach(observation.outputs.savedOutputs) { output in
                            Text(output.name).tag(Optional(output.id))
                        }
                        if let id = surface.outputID, observation.outputs.output(id: id) == nil {
                            Text("Missing Output").tag(Optional(id))
                        }
                    }

                    SurfaceValueSlider(title: "Opacity", state: state, surface: surface, keyPath: \.opacity, range: 0...1, neutral: 1, actionName: "Change Opacity", format: ValueSlider.percentFormat)
                }

                Section("Source") {
                    Picker("Source", selection: Binding(
                        get: { surface.sourceID },
                        set: { id in
                            if let id {
                                state.assignSource(id, toSelectedSurface: ())
                            }
                        }
                    )) {
                        ForEach(state.sources) { source in
                            Label(source.name, systemImage: SidebarView.icon(for: source.kind))
                                .tag(Optional(source.id))
                        }
                    }
                    .labelsHidden()

                    Toggle("Flip Vertically", isOn: Binding(
                        get: { surface.isFlippedVertically },
                        set: { value in
                            state.updateSelectedSurface(actionName: L("Flip Vertically")) { $0.isFlippedVertically = value }
                        }
                    ))
                }

                if let media = surface.sourceID.flatMap({ state.source(id: $0) }), case .shader = media.kind,
                   let shader = state.runtimeSource(for: media.id) as? ShaderSource {
                    ShaderInputsSection(state: state, media: media, shader: shader.shader)
                    if shader.shader.usesAudio {
                        AudioInputSection(state: state, media: media, shader: shader)
                    }
                }

                if let media = surface.sourceID.flatMap({ state.source(id: $0) }), media.hasAudio {
                    Section("Audio") {
                        Toggle("Mute", isOn: Binding(
                            get: { media.isMuted },
                            set: { value in
                                state.updateSource(id: media.id, actionName: value ? "Mute" : "Unmute") { $0.isMuted = value }
                            }
                        ))

                        SourceValueSlider(title: "Volume", state: state, source: media, keyPath: \.volume, range: 0...1, neutral: 1, actionName: "Change Volume", format: ValueSlider.percentFormat)
                            .disabled(media.isMuted)

                        Picker("Output Device", selection: Binding(
                            get: { media.audioOutputDeviceUID ?? "" },
                            set: { uid in
                                state.updateSource(id: media.id, actionName: L("Change Audio Device")) {
                                    $0.audioOutputDeviceUID = uid.isEmpty ? nil : uid
                                }
                            }
                        )) {
                            Text("System Default").tag("")
                            ForEach(audioDevices) { device in
                                Text(device.name).tag(device.uid)
                            }
                            if let uid = media.audioOutputDeviceUID, !audioDevices.contains(where: { $0.uid == uid }) {
                                Text("Unavailable (\(uid))").tag(uid)
                            }
                        }
                        .onAppear { audioDevices = AudioDevices.outputs() }
                    }
                }

                Section("Color") {
                    Picker("Blend Mode", selection: Binding(
                        get: { surface.blendMode },
                        set: { value in
                            state.updateSelectedSurface(actionName: L("Change Blend Mode")) { $0.blendMode = value }
                        }
                    )) {
                        Text("Normal").tag(KasaneCore.BlendMode.normal)
                        Text("Add").tag(KasaneCore.BlendMode.add)
                        Text("Multiply").tag(KasaneCore.BlendMode.multiply)
                        Text("Screen").tag(KasaneCore.BlendMode.screen)
                    }
                    SurfaceValueSlider(title: "Brightness", state: state, surface: surface, keyPath: \.color.brightness, range: -1...1, neutral: 0, actionName: "Change Color")
                    SurfaceValueSlider(title: "Contrast", state: state, surface: surface, keyPath: \.color.contrast, range: 0...2, neutral: 1, actionName: "Change Color")
                    SurfaceValueSlider(title: "Saturation", state: state, surface: surface, keyPath: \.color.saturation, range: 0...2, neutral: 1, actionName: "Change Color")
                    SurfaceValueSlider(title: "Gamma", state: state, surface: surface, keyPath: \.color.gamma, range: 0.2...3, neutral: 1, actionName: "Change Color")
                    SurfaceValueSlider(title: "Hue", state: state, surface: surface, keyPath: \.color.hue, range: -180...180, neutral: 0, actionName: "Change Color", format: ValueSlider.integerFormat)
                    Button("Reset Color") {
                        state.updateSelectedSurface(actionName: L("Reset Color")) { $0.color = .identity }
                    }
                    .disabled(surface.color.isIdentity)
                }

                Section("Edge Fade") {
                    SurfaceValueSlider(title: "Left", state: state, surface: surface, keyPath: \.edgeFade.left, range: 0...0.5, neutral: 0, actionName: "Change Edge Fade")
                    SurfaceValueSlider(title: "Right", state: state, surface: surface, keyPath: \.edgeFade.right, range: 0...0.5, neutral: 0, actionName: "Change Edge Fade")
                    SurfaceValueSlider(title: "Top", state: state, surface: surface, keyPath: \.edgeFade.top, range: 0...0.5, neutral: 0, actionName: "Change Edge Fade")
                    SurfaceValueSlider(title: "Bottom", state: state, surface: surface, keyPath: \.edgeFade.bottom, range: 0...0.5, neutral: 0, actionName: "Change Edge Fade")
                    Text("Fades this surface's edges to transparent. Use it on the side that overlaps a neighboring surface.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("Masks") {
                    ForEach(Array(surface.masks.enumerated()), id: \.offset) { index, mask in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("Mask \(index + 1)")
                                Text("\(mask.points.count)")
                                    .font(.caption)
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                                if !mask.isUsable {
                                    Text("(needs 3+ points)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button(state.activeMaskIndex == index ? "Done" : "Edit") {
                                    if state.activeMaskIndex == index {
                                        state.endMaskEditing()
                                    } else {
                                        state.beginMaskEditing(maskIndex: index)
                                    }
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                Button(role: .destructive) {
                                    state.deleteMask(at: index)
                                } label: {
                                    Image(systemName: "trash")
                                }
                                .buttonStyle(.borderless)
                                .help("Delete Mask")
                            }
                            Toggle("Invert", isOn: Binding(
                                get: { mask.isInverted },
                                set: { value in
                                    state.updateSelectedSurface(actionName: L("Invert Mask")) { $0.masks[index].isInverted = value }
                                }
                            ))
                            Toggle("Curve", isOn: Binding(
                                get: { mask.isSmooth },
                                set: { value in
                                    state.updateSelectedSurface(actionName: L("Change Mask Curve")) { $0.masks[index].isSmooth = value }
                                }
                            ))
                            .help("Connect the points with a smooth curve instead of straight lines.")
                            SurfaceValueSlider(title: "Feather", state: state, surface: surface, keyPath: \.masks[index].feather, range: 0...0.2, neutral: 0, actionName: "Change Feather")
                        }
                        .padding(.vertical, 2)
                    }
                    Button("Draw New Mask") {
                        state.beginNewMask()
                    }
                    Text("Drag mask points in the output pane. Click an edge to add a point, double-click a point to remove it. Polygon and Curve surfaces use Mask 1 as their outline.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if state.activeMaskIndex != nil {
                        Text("Click in the output pane to add points. Drag points to move them, Delete removes one, Return finishes.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("Geometry") {
                    if let index = state.validFocusedHandleIndex {
                        HandleCoordinateFields(state: state, surface: surface, index: index, outputSize: editingOutputPixelSize)
                    } else if !surface.isLocked {
                        if surface.shape.isPolygon {
                            Text("Drag a vertex in the output pane and the source stretches to follow. Click a vertex, or press Tab, to edit its coordinates here.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            Text("Click a corner, or press Tab in the output pane, to edit its coordinates here.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    // 三角形と六角形の面は頂点で形を決めるので、切り抜きの図形と四隅 / メッシュの切り替えは出さない
                    if !surface.shape.isPolygon {
                        Picker("Outline", selection: Binding(
                            get: { surface.clipShape },
                            set: { value in
                                state.updateSelectedSurface(actionName: L("Change Outline")) { $0.clipShape = value }
                            }
                        )) {
                            Text("Rectangle").tag(ClipShape.none)
                            Text("Triangle").tag(ClipShape.triangle)
                            Text("Circle").tag(ClipShape.ellipse)
                            Text("Hexagon").tag(ClipShape.hexagon)
                        }

                        Picker("Shape", selection: Binding(
                            get: {
                                if case .mesh(let mesh) = surface.shape { return mesh.boundaryOnly ? 1 : 2 }
                                return 0
                            },
                            set: { value in
                                switch value {
                                case 1: state.convertSelectedToCurvedEdges()
                                case 2: state.convertSelectedToMesh()
                                default: state.convertSelectedToQuad()
                                }
                            }
                        )) {
                            Text("Quad").tag(0)
                            Text("Curved Edges").tag(1)
                            Text("Mesh").tag(2)
                        }
                        // ポップアップにする。セグメント表示は横に広く、欄の幅 (250pt) に収まらない

                        if case .mesh(let mesh) = surface.shape {
                            Stepper("Columns: \(mesh.columns)", value: Binding(
                                get: { mesh.columns },
                                set: { value in
                                    state.updateSelectedSurface(actionName: L("Change Mesh Size")) {
                                        $0.shape = .mesh(mesh.resampled(columns: value, rows: mesh.rows))
                                    }
                                }
                            ), in: MeshWarp.minimumDivisions...MeshWarp.maximumDivisions)
                            Stepper("Rows: \(mesh.rows)", value: Binding(
                                get: { mesh.rows },
                                set: { value in
                                    state.updateSelectedSurface(actionName: L("Change Mesh Size")) {
                                        $0.shape = .mesh(mesh.resampled(columns: mesh.columns, rows: value))
                                    }
                                }
                            ), in: MeshWarp.minimumDivisions...MeshWarp.maximumDivisions)
                            Toggle("Smooth", isOn: Binding(
                                get: { mesh.interpolation == .smooth },
                                set: { value in
                                    state.updateSelectedSurface(actionName: L("Change Interpolation")) {
                                        var updated = mesh
                                        updated.interpolation = value ? .smooth : .linear
                                        $0.shape = .mesh(updated)
                                    }
                                }
                            ))
                        }
                    }

                    TransformButtons(state: state, aspect: observation.outputs.aspectRatio(of: state.editingOutputID))
                        .disabled(state.selectedSurfaces.allSatisfy(\.isLocked))

                    Button {
                        state.resetSelectedShape()
                    } label: {
                        if surface.shape.isPolygon { Text("Reset Vertices") } else { Text("Reset Output Corners") }
                    }
                    Button("Reset Input Crop") {
                        state.updateSelectedSurface(actionName: L("Reset Crop")) { $0.inputCrop = .unitSquare }
                    }
                    .disabled(surface.inputCrop == .unitSquare)
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
        } else {
            ContentUnavailableView("No Surface Selected", systemImage: "rectangle.dashed")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    /// 座標欄の単位に使う出力のピクセル数。編集中の出力が無ければ最初の登録済み出力、それも無ければ 1920×1080。
    private var editingOutputPixelSize: (width: Double, height: Double) {
        let output = state.editingOutputID.flatMap { observation.outputs.output(id: $0) }
            ?? observation.outputs.choices().compactMap { observation.outputs.outputID(forChoiceKey: $0.key) }.compactMap { observation.outputs.output(id: $0) }.first
        guard let output, output.pixelWidth > 0, output.pixelHeight > 0 else { return (1920, 1080) }
        return (Double(output.pixelWidth), Double(output.pixelHeight))
    }

    private func commitName() {
        defer {
            DispatchQueue.main.async {
                NSApp.keyWindow?.makeFirstResponder(nil)
            }
        }
        let trimmed = nameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != state.selectedSurface?.name else { return }
        state.updateSelectedSurface(actionName: L("Rename Surface")) { $0.name = trimmed }
    }
}


/// サーフェスの数値をスライダーで編集する。ドラッグ中はプレビュー、離したときに 1 回だけ Undo を登録する。
private struct SurfaceValueSlider: View {
    let title: LocalizedStringKey
    let state: MappingState
    let surface: Surface
    let keyPath: WritableKeyPath<Surface, Double>
    let range: ClosedRange<Double>
    /// 変化なしの値。数値のダブルクリックで戻す。
    let neutral: Double
    let actionName: String.LocalizationValue
    var format: (Double) -> String = ValueSlider.decimalFormat

    @State private var dragStart: Surface?

    var body: some View {
        ValueSlider(
            title: title,
            value: surface[keyPath: keyPath],
            range: range,
            format: format,
            onPreview: { value in
                // 表示用の `surface` は間引かれて古いことがあるので、モデルの最新値に対して書く
                guard var updated = state.surface(id: surface.id) else { return }
                updated[keyPath: keyPath] = value
                state.previewSurface(updated)
            },
            onEditingChanged: { editing, value in
                if editing {
                    dragStart = state.surface(id: surface.id)
                } else if let start = dragStart, var current = state.surface(id: start.id) {
                    current[keyPath: keyPath] = value
                    state.updateSurface(current, undoingFrom: start, actionName: String(localized: actionName))
                    dragStart = nil
                }
            },
            onReset: {
                guard let old = state.surface(id: surface.id) else { return }
                var updated = old
                updated[keyPath: keyPath] = neutral
                state.updateSurface(updated, undoingFrom: old, actionName: String(localized: actionName))
            }
        )
    }
}


/// 素材の数値 (音量など) をスライダーで編集する。
private struct SourceValueSlider: View {
    let title: LocalizedStringKey
    let state: MappingState
    let source: MediaSource
    let keyPath: WritableKeyPath<MediaSource, Double>
    let range: ClosedRange<Double>
    let neutral: Double
    let actionName: String.LocalizationValue
    var format: (Double) -> String = ValueSlider.decimalFormat

    @State private var dragStart: MediaSource?

    var body: some View {
        ValueSlider(
            title: title,
            value: source[keyPath: keyPath],
            range: range,
            format: format,
            onPreview: { value in
                guard var updated = state.source(id: source.id) else { return }
                updated[keyPath: keyPath] = value
                state.previewSource(updated)
            },
            onEditingChanged: { editing, value in
                if editing {
                    dragStart = state.source(id: source.id)
                } else if let start = dragStart, var current = state.source(id: start.id) {
                    current[keyPath: keyPath] = value
                    state.updateSource(current, undoingFrom: start, actionName: String(localized: actionName))
                    dragStart = nil
                }
            },
            onReset: {
                state.updateSource(id: source.id, actionName: String(localized: actionName)) { $0[keyPath: keyPath] = neutral }
            }
        )
    }
}


/// 出力の数値 (エッジブレンド) をスライダーで編集する。出力の設定は Undo に載せず、書類の変更として扱う。
/// ドラッグ中は出力ウィンドウにだけ反映し、離したときに変更通知を 1 回送る。
private struct EdgeBlendSlider: View {
    let title: LocalizedStringKey
    let outputs: OutputManager
    let output: OutputDisplay
    let keyPath: WritableKeyPath<OutputDisplay, Double>
    let range: ClosedRange<Double>

    var body: some View {
        ValueSlider(
            title: title,
            value: output[keyPath: keyPath],
            range: range,
            onPreview: { value in
                outputs.previewOutput(id: output.id) { $0[keyPath: keyPath] = value }
            },
            onEditingChanged: { editing, value in
                guard !editing else { return }
                outputs.updateOutput(id: output.id) { $0[keyPath: keyPath] = value }
            }
        )
    }
}


/// フォーカス中のハンドルの座標 (出力ピクセル、左上原点)。Return で確定し Undo に載る。
private struct HandleCoordinateFields: View {
    let state: MappingState
    let surface: Surface
    let index: Int
    let outputSize: (width: Double, height: Double)

    @State private var xText = ""
    @State private var yText = ""

    private var handles: [SIMD2<Double>] { SurfaceOutline.handles(of: surface.shape) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(String(format: L("Point %lld of %lld"), index + 1, handles.count))
                Spacer()
                Button { focus(index - 1) } label: { Image(systemName: "chevron.left") }
                    .buttonStyle(.bordered).controlSize(.small)
                    .disabled(index == 0)
                    .help("Previous Point")
                Button { focus(index + 1) } label: { Image(systemName: "chevron.right") }
                    .buttonStyle(.bordered).controlSize(.small)
                    .disabled(index + 1 >= handles.count)
                    .help("Next Point")
            }
            HStack {
                Text("X")
                TextField("X", text: $xText).onSubmit(commit)
                Text("Y")
                TextField("Y", text: $yText).onSubmit(commit)
                Text("px").foregroundStyle(.secondary)
            }
            .textFieldStyle(.roundedBorder)
        }
        .onAppear(perform: load)
        .onChange(of: index) { _, _ in load() }
        .onChange(of: surface.shape) { _, _ in load() }
    }

    private func focus(_ newIndex: Int) {
        guard handles.indices.contains(newIndex) else { return }
        state.focusedHandleIndex = newIndex
    }

    private func load() {
        guard handles.indices.contains(index) else { return }
        let p = handles[index]
        xText = ((p.x + 1) / 2 * outputSize.width).formatted(.number.precision(.fractionLength(1)).grouping(.never))
        yText = ((1 - p.y) / 2 * outputSize.height).formatted(.number.precision(.fractionLength(1)).grouping(.never))
    }

    private func commit() {
        // "1920/3" のような式も受け付ける
        guard handles.indices.contains(index), let x = ArithmeticExpression.evaluate(xText),
              let y = ArithmeticExpression.evaluate(yText)
        else {
            load()
            return
        }
        let point = SIMD2(x / outputSize.width * 2 - 1, 1 - y / outputSize.height * 2)
        guard point != handles[index] else { return }
        state.updateSelectedSurface(actionName: SurfaceOutline.moveActionName(for: surface.shape)) { $0.shape = SurfaceOutline.shape($0.shape, movingHandle: index, to: point) }
    }
}


/// シェーダー素材 (ISF) の入力。値は素材ごとに書類へ保存し、Undo に載せる。
private struct ShaderInputsSection: View {
    let state: MappingState
    let media: MediaSource
    let shader: ISFShader

    var body: some View {
        Section("Shader") {
            if !shader.description.isEmpty {
                Text(verbatim: ShaderSource.localized(shader.description))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            ForEach(shader.inputs, id: \.name) { input in
                control(for: input)
            }
            if shader.inputs.contains(where: { $0.kind == .image && media.shaderImageInputs[$0.name] == nil }) {
                Text("This shader is an effect. Choose the source it applies to.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if shader.inputs.isEmpty {
                Text("This shader has no settings.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Button("Reset Shader Settings") {
                    state.updateSource(id: media.id, actionName: L("Reset Shader Settings")) { $0.shaderValues = [:] }
                }
                .disabled(media.shaderValues.isEmpty)
            }
        }
    }

    private func value(of input: ISFShader.Input) -> [Double] {
        media.shaderValues[input.name].flatMap { $0.count == input.componentCount ? $0 : nil } ?? input.defaultValue
    }

    private func set(_ input: ISFShader.Input, to value: [Double]) {
        state.updateSource(id: media.id, actionName: L("Change Shader Setting")) { $0.shaderValues[input.name] = value }
    }

    @ViewBuilder
    private func control(for input: ISFShader.Input) -> some View {
        let current = value(of: input)
        // 同梱のプリセットのラベルは Shaders.xcstrings で訳す
        let label = ShaderSource.localized(input.label)
        switch input.kind {
        case .float:
            ShaderSlider(state: state, mediaID: media.id, input: input, component: 0, value: current[0], title: label,
                         range: (input.minimum?.first ?? 0)...(input.maximum?.first ?? 1))
        case .point2D:
            ShaderSlider(state: state, mediaID: media.id, input: input, component: 0, value: current[0], title: label + " X",
                         range: (input.minimum?.first ?? 0)...(input.maximum?.first ?? 1))
            ShaderSlider(state: state, mediaID: media.id, input: input, component: 1, value: current[1], title: label + " Y",
                         range: (input.minimum?.dropFirst().first ?? 0)...(input.maximum?.dropFirst().first ?? 1))
        case .bool, .event:
            Toggle(isOn: Binding(get: { current[0] > 0.5 }, set: { set(input, to: [$0 ? 1 : 0]) })) {
                Text(verbatim: label)
            }
        case .long:
            if input.choices.isEmpty {
                Stepper(value: Binding(get: { Int(current[0]) }, set: { set(input, to: [Double($0)]) }),
                        in: Int(input.minimum?.first ?? 0)...Int(input.maximum?.first ?? 10)) {
                    Text(verbatim: "\(label): \(Int(current[0]))")
                }
            } else {
                Picker(selection: Binding(get: { Int(current[0]) }, set: { set(input, to: [Double($0)]) })) {
                    ForEach(input.choices, id: \.value) { choice in
                        Text(verbatim: ShaderSource.localized(choice.label)).tag(choice.value)
                    }
                } label: {
                    Text(verbatim: label)
                }
            }
        case .audio, .audioFFT:
            // 機器と感度は下の「音声の入力」でまとめて選ぶ
            LabeledContent {
                Text(input.kind == .audio ? "Waveform" : "Spectrum")
            } label: {
                Text(verbatim: label)
            }
        case .image:
            Picker(selection: Binding(
                get: { media.shaderImageInputs[input.name] },
                set: { id in
                    state.updateSource(id: media.id, actionName: L("Change Shader Input")) { $0.shaderImageInputs[input.name] = id }
                }
            )) {
                Text("None").tag(Optional<UUID>.none)
                // 自分自身は選べない (描きながら読むことになる)
                ForEach(state.sources.filter { $0.id != media.id }) { source in
                    Label(source.name, systemImage: SidebarView.icon(for: source.kind))
                        .tag(Optional(source.id))
                }
                if let id = media.shaderImageInputs[input.name], state.source(id: id) == nil {
                    Text("Missing Source").tag(Optional(id))
                }
            } label: {
                Text(verbatim: label)
            }
        case .color:
            ColorPicker(selection: Binding(
                get: { Color(.sRGB, red: current[0], green: current[1], blue: current[2], opacity: current[3]) },
                set: { color in
                    guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return }
                    set(input, to: [rgb.redComponent, rgb.greenComponent, rgb.blueComponent, rgb.alphaComponent].map(Double.init))
                }
            ), supportsOpacity: true) {
                Text(verbatim: label)
            }
        }
    }
}


/// シェーダー素材の音声の入力。機器と感度は素材ごとに書類へ保存し、いまの音量をメーターで見せる。
private struct AudioInputSection: View {
    let state: MappingState
    let media: MediaSource
    let shader: ShaderSource
    @State private var devices: [AudioDevice] = []

    var body: some View {
        Section("Audio Input") {
            Picker("Input Device", selection: Binding(
                get: { media.audioInputDeviceUID ?? "" },
                set: { uid in
                    state.updateSource(id: media.id, actionName: L("Change Audio Input")) {
                        $0.audioInputDeviceUID = uid.isEmpty ? nil : uid
                    }
                }
            )) {
                Text("System Default").tag("")
                ForEach(devices) { device in
                    Text(device.name).tag(device.uid)
                }
                if let uid = media.audioInputDeviceUID, !devices.contains(where: { $0.uid == uid }) {
                    Text("Unavailable (\(uid))").tag(uid)
                }
            }
            .onAppear { devices = AudioDevices.inputs() }

            SourceValueSlider(title: "Sensitivity", state: state, source: media, keyPath: \.audioInputGain, range: -20...40, neutral: 0,
                              actionName: "Change Sensitivity", format: { $0.formatted(.number.precision(.fractionLength(0)).sign(strategy: .always(includingZero: false))) + " dB" })

            // MappingState は Observable でないので、メーターは時間で描き直す
            TimelineView(.periodic(from: .now, by: 0.1)) { _ in
                AudioLevelRow(level: shader.audioLevel, status: shader.audioStatus)
            }
        }
    }
}

private struct AudioLevelRow: View {
    let level: Float
    let status: AudioInput.Status?

    var body: some View {
        LabeledContent("Level") {
            ProgressView(value: Double(level))
        }
        switch status {
        case .denied:
            Text("Microphone access is not allowed. Enable it in System Settings > Privacy & Security > Microphone.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Button("Open Privacy Settings") {
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
                    NSWorkspace.shared.open(url)
                }
            }
        case .unavailable:
            Text("The audio input device is not connected.")
                .font(.caption)
                .foregroundStyle(.secondary)
        case nil:
            Text("The shader is paused or not shown, so it is not listening.")
                .font(.caption)
                .foregroundStyle(.secondary)
        case .starting, .running:
            EmptyView()
        }
    }
}


/// シェーダーの数値の入力 1 つ分 (座標なら X か Y)。ドラッグ中はプレビュー、離したときに Undo を 1 つ登録する。
private struct ShaderSlider: View {
    let state: MappingState
    let mediaID: UUID
    let input: ISFShader.Input
    let component: Int
    /// 今の値。state は Observable でないので、値を渡さないと Undo やドラッグの確定のあとに描き直されず、つまみが古い位置へ戻る
    let value: Double
    let title: String
    let range: ClosedRange<Double>

    @State private var dragStart: MediaSource?

    private func values(in media: MediaSource) -> [Double] {
        media.shaderValues[input.name].flatMap { $0.count == input.componentCount ? $0 : nil } ?? input.defaultValue
    }

    private func setting(_ value: Double, in media: MediaSource) -> MediaSource {
        var updated = media
        var list = values(in: media)
        list[component] = value
        updated.shaderValues[input.name] = list
        return updated
    }

    var body: some View {
        let range = range.lowerBound < range.upperBound ? range : 0...1
        ValueSlider(
            title: "",
            value: value,
            range: range,
            format: ValueSlider.adaptiveFormat(range: range, step: input.step),
            onPreview: { value in
                guard let current = state.source(id: mediaID) else { return }
                state.previewSource(setting(value, in: current))
            },
            onEditingChanged: { editing, value in
                if editing {
                    dragStart = state.source(id: mediaID)
                } else if let start = dragStart, let current = state.source(id: mediaID) {
                    state.updateSource(setting(value, in: current), undoingFrom: start, actionName: L("Change Shader Setting"))
                    dragStart = nil
                }
            },
            onReset: {
                guard let current = state.source(id: mediaID) else { return }
                state.updateSource(setting(input.defaultValue[component], in: current), undoingFrom: current, actionName: L("Change Shader Setting"))
            },
            verbatimTitle: title,
            step: input.step
        )
    }
}


/// 選択中の面をまとめて回す / 拡縮するボタン。出力ペインのつまみと同じ中心 (選択の外接矩形の中心) を使う。
private struct TransformButtons: View {
    let state: MappingState
    /// 出力ペインの枠の縦横比。
    let aspect: Double

    var body: some View {
        // 2 × 2 に並べる (横一列だとインスペクタの既定の幅 250pt に収まらない)。ボタンは列の幅にそろえる
        LabeledContent("Rotate") {
            Grid(horizontalSpacing: 4, verticalSpacing: 4) {
                GridRow {
                    Button { state.rotateSelectedSurfaces(byDegrees: 90, aspect: aspect) } label: { Label("90°", systemImage: "rotate.left").frame(maxWidth: .infinity) }
                        .help("Rotate 90° Counterclockwise")
                    Button { state.rotateSelectedSurfaces(byDegrees: -90, aspect: aspect) } label: { Label("90°", systemImage: "rotate.right").frame(maxWidth: .infinity) }
                        .help("Rotate 90° Clockwise")
                }
                GridRow {
                    Button { state.rotateSelectedSurfaces(byDegrees: 1, aspect: aspect) } label: { Label("1°", systemImage: "rotate.left").frame(maxWidth: .infinity) }
                        .help("Rotate 1° Counterclockwise")
                    Button { state.rotateSelectedSurfaces(byDegrees: -1, aspect: aspect) } label: { Label("1°", systemImage: "rotate.right").frame(maxWidth: .infinity) }
                        .help("Rotate 1° Clockwise")
                }
            }
            .labelStyle(.titleAndIcon)
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        LabeledContent("Scale") {
            Grid(horizontalSpacing: 4, verticalSpacing: 4) {
                GridRow {
                    Button { state.scaleSelectedSurfaces(by: 1 / 1.1) } label: { Text("−10%").frame(maxWidth: .infinity) }
                    Button { state.scaleSelectedSurfaces(by: 1.1) } label: { Text("+10%").frame(maxWidth: .infinity) }
                }
                GridRow {
                    Button { state.scaleSelectedSurfaces(by: 1 / 1.01) } label: { Text("−1%").frame(maxWidth: .infinity) }
                    Button { state.scaleSelectedSurfaces(by: 1.01) } label: { Text("+1%").frame(maxWidth: .infinity) }
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        Text("In the output pane, drag the round knob to rotate and the square knob to scale. Hold Shift for steps.")
            .font(.caption)
            .foregroundStyle(.secondary)
    }
}


/// 出力 (プロジェクター) の名前。タブとサイドバーの表示に使う。Return で確定。
private struct OutputNameField: View {
    let outputs: OutputManager
    let output: OutputDisplay

    @State private var draft = ""

    var body: some View {
        TextField("Name", text: $draft)
            .onSubmit(commit)
            .onAppear { draft = output.name }
            .onChange(of: output.id) { _, _ in draft = output.name }
            .onChange(of: output.name) { _, name in draft = name }
    }

    private func commit() {
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != output.name else {
            draft = output.name
            return
        }
        outputs.updateOutput(id: output.id) { $0.name = trimmed }
        DispatchQueue.main.async {
            NSApp.keyWindow?.makeFirstResponder(nil)
        }
    }
}

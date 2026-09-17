import AppKit
import SwiftUI
import KasaneCore

/// 右インスペクタ。選択中のサーフェスの属性を編集する。
struct InspectorView: View {
    let observation: StateObservation

    @State private var nameDraft = ""
    @State private var opacityDragStart: Surface?
    @State private var volumeDragStart: MediaSource?
    @State private var featherDragStart: Surface?
    @State private var audioDevices: [AudioOutputDevice] = []

    private var state: MappingState { observation.state }

    var body: some View {
        let _ = observation.revision
        if let surface = state.selectedSurface {
            Form {
                if let outputID = state.editingOutputID, let output = observation.outputs.output(id: outputID) {
                    Section("Editing Output: \(output.name)") {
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

                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Opacity")
                            Spacer()
                            Text(surface.opacity, format: .percent.precision(.fractionLength(0)))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        Slider(
                            value: Binding(
                                get: { surface.opacity },
                                set: { value in
                                    var updated = surface
                                    updated.opacity = value
                                    state.previewSurface(updated)
                                }
                            ),
                            in: 0...1,
                            onEditingChanged: { editing in
                                if editing {
                                    opacityDragStart = state.selectedSurface
                                } else if let start = opacityDragStart, let current = state.selectedSurface, current.id == start.id {
                                    state.updateSurface(current, undoingFrom: start, actionName: L("Change Opacity"))
                                    opacityDragStart = nil
                                }
                            }
                        )
                    }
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

                if let media = surface.sourceID.flatMap({ state.source(id: $0) }), media.hasAudio {
                    Section("Audio") {
                        Toggle("Mute", isOn: Binding(
                            get: { media.isMuted },
                            set: { value in
                                state.updateSource(id: media.id, actionName: value ? "Mute" : "Unmute") { $0.isMuted = value }
                            }
                        ))

                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("Volume")
                                Spacer()
                                Text(media.volume, format: .percent.precision(.fractionLength(0)))
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                            Slider(
                                value: Binding(
                                    get: { media.volume },
                                    set: { value in
                                        var updated = media
                                        updated.volume = value
                                        state.previewSource(updated)
                                    }
                                ),
                                in: 0...1,
                                onEditingChanged: { editing in
                                    if editing {
                                        volumeDragStart = state.source(id: media.id)
                                    } else if let start = volumeDragStart, let current = state.source(id: media.id), current.id == start.id {
                                        state.updateSource(current, undoingFrom: start, actionName: L("Change Volume"))
                                        volumeDragStart = nil
                                    }
                                }
                            )
                        }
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
                        .onAppear { audioDevices = AudioOutputDevices.all() }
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
                    SurfaceValueSlider(title: "Hue", state: state, surface: surface, keyPath: \.color.hue, range: -180...180, neutral: 0, actionName: "Change Color", format: .number.precision(.fractionLength(0)))
                    Button("Reset Color") {
                        state.updateSelectedSurface(actionName: L("Reset Color")) { $0.color = .identity }
                    }
                    .disabled(surface.color.isIdentity)
                }

                Section("Output") {
                    Picker("Output", selection: Binding(
                        get: { observation.outputs.choiceKey(for: surface.outputID) },
                        set: { key in
                            let id = observation.outputs.outputID(forChoiceKey: key)
                            state.updateSelectedSurface(actionName: L("Assign Output")) { $0.outputID = id }
                        }
                    )) {
                        ForEach(observation.outputs.choices()) { choice in
                            Text(choice.title).tag(choice.key)
                        }
                        if let id = surface.outputID, observation.outputs.output(id: id) == nil {
                            Text("Missing Output").tag(observation.outputs.choiceKey(for: id))
                        }
                    }
                    .labelsHidden()
                    Text("Registered outputs and connected displays. Turn the fullscreen window on or off from the Output menu.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("Masks") {
                    ForEach(Array(surface.masks.enumerated()), id: \.offset) { index, mask in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("Mask \(index + 1)")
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
                            HStack {
                                Text("Feather")
                                Slider(
                                    value: Binding(
                                        get: { mask.feather },
                                        set: { value in
                                            var updated = surface
                                            updated.masks[index].feather = value
                                            state.previewSurface(updated)
                                        }
                                    ),
                                    in: 0...0.2,
                                    onEditingChanged: { editing in
                                        if editing {
                                            featherDragStart = state.selectedSurface
                                        } else if let start = featherDragStart, let current = state.selectedSurface, current.id == start.id {
                                            state.updateSurface(current, undoingFrom: start, actionName: L("Change Feather"))
                                            featherDragStart = nil
                                        }
                                    }
                                )
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    Button("Draw New Mask") {
                        state.beginNewMask()
                    }
                    if state.activeMaskIndex != nil {
                        Text("Click in the output pane to add points. Drag points to move them, Delete removes one, Return finishes.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("Geometry") {
                    Picker("Shape", selection: Binding(
                        get: { if case .mesh = surface.shape { return 1 } else { return 0 } },
                        set: { value in
                            if value == 1 { state.convertSelectedToMesh() } else { state.convertSelectedToQuad() }
                        }
                    )) {
                        Text("Quad").tag(0)
                        Text("Mesh").tag(1)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()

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

                    Button("Reset Output Corners") {
                        state.resetSelectedShape()
                    }
                    Button("Reset Input Crop") {
                        state.updateSelectedSurface(actionName: L("Reset Crop")) { $0.inputCrop = .unitSquare }
                    }
                    .disabled(surface.inputCrop == .unitSquare)
                }
            }
            .formStyle(.grouped)
        } else {
            ContentUnavailableView("No Surface Selected", systemImage: "rectangle.dashed")
        }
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
    /// 変化なしの値。ダブルクリックで戻す。
    let neutral: Double
    let actionName: String.LocalizationValue
    var format: FloatingPointFormatStyle<Double> = .number.precision(.fractionLength(2))

    @State private var dragStart: Surface?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                Text(surface[keyPath: keyPath], format: format)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .onTapGesture(count: 2) {
                        state.updateSelectedSurface(actionName: String(localized: actionName)) { $0[keyPath: keyPath] = neutral }
                    }
            }
            Slider(
                value: Binding(
                    get: { surface[keyPath: keyPath] },
                    set: { value in
                        var updated = surface
                        updated[keyPath: keyPath] = value
                        state.previewSurface(updated)
                    }
                ),
                in: range,
                onEditingChanged: { editing in
                    if editing {
                        dragStart = state.selectedSurface
                    } else if let start = dragStart, let current = state.selectedSurface, current.id == start.id {
                        state.updateSurface(current, undoingFrom: start, actionName: String(localized: actionName))
                        dragStart = nil
                    }
                }
            )
        }
    }
}


/// 出力の数値 (エッジブレンド) をスライダーで編集する。出力の設定は Undo に載せず、書類の変更として扱う。
private struct EdgeBlendSlider: View {
    let title: LocalizedStringKey
    let outputs: OutputManager
    let output: OutputDisplay
    let keyPath: WritableKeyPath<OutputDisplay, Double>
    let range: ClosedRange<Double>

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                Text(output[keyPath: keyPath], format: .number.precision(.fractionLength(2)))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            Slider(
                value: Binding(
                    get: { output[keyPath: keyPath] },
                    set: { value in outputs.updateOutput(id: output.id) { $0[keyPath: keyPath] = value } }
                ),
                in: range
            )
        }
    }
}

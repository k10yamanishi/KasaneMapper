import AppKit
import SwiftUI
import KasaneCore

/// 右インスペクタ。選択中のサーフェスの属性を編集する。
struct InspectorView: View {
    let observation: StateObservation

    @State private var nameDraft = ""
    @State private var opacityDragStart: Surface?
    @State private var volumeDragStart: MediaSource?
    @State private var audioDevices: [AudioOutputDevice] = []

    private var state: MappingState { observation.state }

    var body: some View {
        let _ = observation.revision
        if let surface = state.selectedSurface {
            Form {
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

                Section("Output") {
                    Picker("Output", selection: Binding(
                        get: { surface.outputID },
                        set: { id in
                            state.updateSelectedSurface(actionName: L("Assign Output")) { $0.outputID = id }
                        }
                    )) {
                        Text("All Outputs").tag(UUID?.none)
                        ForEach(observation.outputs.savedOutputs) { output in
                            Text(output.name).tag(Optional(output.id))
                        }
                        if let id = surface.outputID, observation.outputs.output(id: id) == nil {
                            Text("Missing Output").tag(Optional(id))
                        }
                    }
                    .labelsHidden()
                    if observation.outputs.savedOutputs.isEmpty {
                        Text("Open a display from the Output menu to assign surfaces to it here.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("Geometry") {
                    Button("Reset Output Corners") {
                        state.updateSelectedSurface(actionName: L("Reset Corners")) { $0.shape = .quad(MappingState.defaultQuad) }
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

import SwiftUI
import KasaneCore

/// 右インスペクタ。選択中のサーフェスの属性を編集する。
struct InspectorView: View {
    let observation: StateObservation

    @State private var nameDraft = ""
    @State private var opacityDragStart: Surface?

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
                                    state.updateSurface(current, undoingFrom: start, actionName: "Change Opacity")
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
                            state.updateSelectedSurface(actionName: "Flip Vertically") { $0.isFlippedVertically = value }
                        }
                    ))
                }

                Section("Geometry") {
                    Button("Reset Output Corners") {
                        state.updateSelectedSurface(actionName: "Reset Corners") { $0.shape = .quad(MappingState.defaultQuad) }
                    }
                    Button("Reset Input Crop") {
                        state.updateSelectedSurface(actionName: "Reset Crop") { $0.inputCrop = .unitSquare }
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
        let trimmed = nameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != state.selectedSurface?.name else { return }
        state.updateSelectedSurface(actionName: "Rename Surface") { $0.name = trimmed }
    }
}

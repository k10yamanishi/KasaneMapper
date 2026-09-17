import SwiftUI
import KasaneCore

/// 左サイドバー。サーフェス (手前が上) と素材ライブラリの一覧。
struct SidebarView: View {
    let observation: StateObservation

    private var state: MappingState { observation.state }

    var body: some View {
        let _ = observation.revision
        List(selection: selectionBinding) {
            Section("Surfaces") {
                ForEach(state.surfaces.reversed()) { surface in
                    SurfaceRow(surface: surface, state: state)
                        .tag(surface.id)
                }
            }
            Section("Sources") {
                ForEach(state.sources) { source in
                    Label(source.name, systemImage: Self.icon(for: source.kind))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .tag(UUID())
                }
            }
        }
        .listStyle(.sidebar)
    }

    private var selectionBinding: Binding<UUID?> {
        Binding(
            get: { state.selectedSurfaceID },
            set: { id in
                // 素材の行は選べないので、サーフェス以外は無視する
                if let id, state.surface(id: id) != nil {
                    state.select(id)
                }
            }
        )
    }

    static func icon(for kind: SourceKind) -> String {
        switch kind {
        case .testPattern: return "checkerboard.rectangle"
        case .image: return "photo"
        case .video: return "film"
        case .syphon: return "antenna.radiowaves.left.and.right"
        }
    }
}

private struct SurfaceRow: View {
    let surface: Surface
    let state: MappingState

    var body: some View {
        HStack {
            Button {
                var updated = surface
                updated.isVisible.toggle()
                state.updateSurface(updated, undoingFrom: surface, actionName: surface.isVisible ? "Hide Surface" : "Show Surface")
            } label: {
                Image(systemName: surface.isVisible ? "eye" : "eye.slash")
                    .foregroundStyle(surface.isVisible ? .primary : .secondary)
            }
            .buttonStyle(.plain)
            .help(surface.isVisible ? "Hide" : "Show")

            Text(surface.name)
                .lineLimit(1)
                .foregroundStyle(surface.isVisible ? .primary : .secondary)

            Spacer()

            if let sourceID = surface.sourceID, let source = state.source(id: sourceID) {
                Image(systemName: SidebarView.icon(for: source.kind))
                    .foregroundStyle(.secondary)
                    .help(source.name)
            }
        }
    }
}

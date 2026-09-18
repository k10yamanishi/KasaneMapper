import Foundation
import Observation

/// SwiftUI から `MappingState` と `OutputManager` を監視するための橋渡し。
///
/// どちらも Observable ではないので、変更通知のたびに `revision` を進めて再描画を促す。
/// ドラッグ中の一時的な変更は毎イベント来るので、SwiftUI の再描画は 1 秒に数回に間引く。
@MainActor
@Observable
final class StateObservation: MappingStateObserver {
    let state: MappingState
    let outputs: OutputManager
    private(set) var revision = 0

    @ObservationIgnored private var previewBumpScheduled = false
    /// ドラッグ中に SwiftUI を更新する間隔。
    @ObservationIgnored private let previewInterval: TimeInterval = 0.15

    init(state: MappingState, outputs: OutputManager) {
        self.state = state
        self.outputs = outputs
        state.addObserver(self)
    }

    func mappingStateDidChange(_ state: MappingState) {
        revision += 1
    }

    func mappingStateDidPreview(_ state: MappingState) {
        guard !previewBumpScheduled else { return }
        previewBumpScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + previewInterval) { [weak self] in
            guard let self else { return }
            self.previewBumpScheduled = false
            self.revision += 1
        }
    }

    func outputsDidChange() {
        revision += 1
    }
}

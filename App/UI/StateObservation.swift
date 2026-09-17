import Foundation
import Observation

/// SwiftUI から `MappingState` と `OutputManager` を監視するための橋渡し。
///
/// どちらも Observable ではないので、変更通知のたびに `revision` を進めて再描画を促す。
/// ビューは `body` の先頭で `revision` を読んで依存関係を作り、そのあと `state` / `outputs` を直接読む。
@MainActor
@Observable
final class StateObservation: MappingStateObserver {
    let state: MappingState
    let outputs: OutputManager
    private(set) var revision = 0

    init(state: MappingState, outputs: OutputManager) {
        self.state = state
        self.outputs = outputs
        state.addObserver(self)
    }

    func mappingStateDidChange(_ state: MappingState) {
        revision += 1
    }

    func outputsDidChange() {
        revision += 1
    }
}

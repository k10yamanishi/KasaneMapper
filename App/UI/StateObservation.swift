import Foundation
import Observation

/// SwiftUI から `MappingState` を監視するための橋渡し。
///
/// `MappingState` 自体は Observable ではないので、変更通知のたびに `revision` を進めて再描画を促す。
/// ビューは `body` の先頭で `revision` を読んで依存関係を作り、そのあと `state` を直接読む。
@MainActor
@Observable
final class StateObservation: MappingStateObserver {
    let state: MappingState
    private(set) var revision = 0

    init(state: MappingState) {
        self.state = state
        state.addObserver(self)
    }

    func mappingStateDidChange(_ state: MappingState) {
        revision += 1
    }
}

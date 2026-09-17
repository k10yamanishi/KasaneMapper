import Foundation
import KasaneCore

/// 状態変化の通知を受け取る側。弱参照で保持されるので登録解除は不要。
@MainActor
protocol MappingStateObserver: AnyObject {
    func mappingStateDidChange(_ state: MappingState)
}

/// 1 つの書類の編集状態。エディタと出力ウィンドウが共有する。
///
/// Quad と反転は Undo に載せ、素材の差し替えは Undo に載せずに書類の変更フラグだけ立てる。
@MainActor
final class MappingState {
    static let defaultQuad = Quad(
        p0: [-0.6, 0.6],
        p1: [0.6, 0.6],
        p2: [0.6, -0.6],
        p3: [-0.6, -0.6]
    )

    /// Undo の登録先。書類が持つ UndoManager を差し込む。
    weak var undoManager: UndoManager?
    /// Undo に載せない変更 (素材の差し替えなど) が起きたときに呼ばれる。
    var onNonUndoableChange: (@MainActor () -> Void)?

    /// 出力 NDC 上の 4 隅。
    private(set) var quad: Quad = MappingState.defaultQuad {
        didSet { notifyObservers() }
    }

    /// 素材を上下反転して貼るか。OpenGL 由来の Syphon サーバーなどで使う。
    private(set) var flipVertically = false {
        didSet { notifyObservers() }
    }

    /// Quad に貼る素材。差し替えると前の素材は停止される。
    var source: any TextureSource {
        didSet {
            if oldValue !== source {
                oldValue.stop()
            }
            notifyObservers()
            onNonUndoableChange?()
        }
    }

    private let observers = NSHashTable<AnyObject>.weakObjects()

    init(initialSource: any TextureSource) {
        source = initialSource
    }

    func addObserver(_ observer: MappingStateObserver) {
        observers.add(observer)
    }

    func removeObserver(_ observer: MappingStateObserver) {
        observers.remove(observer)
    }

    // MARK: - Quad

    /// ドラッグ中の一時的な更新。Undo には載せない。確定時に `applyQuad` を呼ぶ。
    func previewQuad(_ newQuad: Quad) {
        if quad != newQuad {
            quad = newQuad
        }
    }

    /// Quad を確定し、`oldQuad` へ戻す Undo を登録する。
    func applyQuad(_ newQuad: Quad, undoingFrom oldQuad: Quad, actionName: String = "Move Corner") {
        if oldQuad != newQuad {
            undoManager?.registerUndo(withTarget: self) { target in
                MainActor.assumeIsolated {
                    target.applyQuad(oldQuad, undoingFrom: newQuad, actionName: actionName)
                }
            }
            undoManager?.setActionName(actionName)
        }
        if quad != newQuad {
            quad = newQuad
        }
    }

    func resetQuad() {
        applyQuad(Self.defaultQuad, undoingFrom: quad, actionName: "Reset Corners")
    }

    // MARK: - Flip

    func setFlipVertically(_ flag: Bool) {
        guard flag != flipVertically else { return }
        undoManager?.registerUndo(withTarget: self) { target in
            MainActor.assumeIsolated {
                target.setFlipVertically(!flag)
            }
        }
        undoManager?.setActionName("Flip Vertically")
        flipVertically = flag
    }

    func toggleFlip() {
        setFlipVertically(!flipVertically)
    }

    // MARK: - Playback

    func togglePlayback() {
        source.setPaused(!source.isPaused)
        notifyObservers()
    }

    // MARK: - Loading

    /// 読み込み時に Undo を登録せず直接設定する。
    func load(quad: Quad, flipVertically: Bool) {
        self.quad = quad
        self.flipVertically = flipVertically
    }

    private func notifyObservers() {
        for case let observer as MappingStateObserver in observers.allObjects {
            observer.mappingStateDidChange(self)
        }
    }
}

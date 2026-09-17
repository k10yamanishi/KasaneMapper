import Foundation
import KasaneCore

/// 状態変化の通知を受け取る側。弱参照で保持されるので登録解除は不要。
@MainActor
protocol MappingStateObserver: AnyObject {
    func mappingStateDidChange(_ state: MappingState)
}

/// エディタと出力ウィンドウが共有する編集状態。
///
/// 変更は必ずこのクラスのプロパティ経由で行い、観測者へ通知する。
/// Phase 1 で `MappingProject` 全体を持つ形に育てる。
@MainActor
final class MappingState {
    static let defaultQuad = Quad(
        p0: [-0.6, 0.6],
        p1: [0.6, 0.6],
        p2: [0.6, -0.6],
        p3: [-0.6, -0.6]
    )

    /// 出力 NDC 上の 4 隅。
    var quad: Quad = MappingState.defaultQuad {
        didSet { notifyObservers() }
    }

    /// Quad に貼る素材。差し替えると前の素材は停止される。
    var source: any TextureSource {
        didSet {
            if oldValue !== source {
                oldValue.stop()
            }
            notifyObservers()
        }
    }

    /// 素材を上下反転して貼るか。OpenGL 由来の Syphon サーバーなどで使う。
    var flipVertically = false {
        didSet { notifyObservers() }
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

    func resetQuad() {
        quad = Self.defaultQuad
    }

    func toggleFlip() {
        flipVertically.toggle()
    }

    func togglePlayback() {
        source.setPaused(!source.isPaused)
        notifyObservers()
    }

    private func notifyObservers() {
        for case let observer as MappingStateObserver in observers.allObjects {
            observer.mappingStateDidChange(self)
        }
    }
}

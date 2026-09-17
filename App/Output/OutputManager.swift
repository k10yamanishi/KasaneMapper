import AppKit
import KasaneCore

/// 1 つの書類に属する出力ウィンドウの集合。
///
/// 「開いておきたい出力」をディスプレイの UUID で覚えておき、抜き差しされても再接続時に自動で復帰する。
@MainActor
final class OutputManager: NSObject {
    private let state: MappingState
    private let renderer: QuadRenderer
    /// key: `DisplayInfo.key`
    private var controllers: [String: OutputWindowController] = [:]
    /// 開いておきたい出力。接続されていないディスプレイの分も含む。
    private var desired: [String: OutputDisplay] = [:]

    /// ユーザー操作で出力の構成が変わったときに呼ばれる。書類の変更フラグに使う。
    var onChange: (@MainActor () -> Void)?
    /// 出力の構成 (接続状態を含む) が変わったときに投げる。object はこの OutputManager。
    static let didChangeNotification = Notification.Name("KasaneOutputManagerDidChange")

    init(state: MappingState, renderer: QuadRenderer) {
        self.state = state
        self.renderer = renderer
        super.init()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screensDidChange(_:)),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
    }

    // MARK: - Queries

    var hasOutputs: Bool { !desired.isEmpty }

    func isActive(_ display: DisplayInfo) -> Bool {
        controllers[display.key] != nil
    }

    func isDesired(_ display: DisplayInfo) -> Bool {
        desired[display.key] != nil
    }

    /// 保存用。名前順。
    var savedOutputs: [OutputDisplay] {
        desired.values.sorted { $0.name < $1.name }
    }

    func output(id: UUID) -> OutputDisplay? {
        desired.values.first { $0.id == id }
    }

    // MARK: - User actions

    func toggle(_ display: DisplayInfo) {
        if isDesired(display) {
            desired[display.key] = nil
            closeWindow(for: display.key)
        } else {
            desired[display.key] = display.asOutputDisplay(keeping: nil)
            openWindow(for: display)
        }
        onChange?()
        postDidChange()
    }

    func closeAll() {
        guard !desired.isEmpty || !controllers.isEmpty else { return }
        desired.removeAll()
        for key in Array(controllers.keys) {
            closeWindow(for: key)
        }
        onChange?()
        postDidChange()
    }

    // MARK: - Persistence

    /// 保存データから復元する。変更フラグは立てない。
    func restore(_ outputs: [OutputDisplay]) {
        for key in Array(controllers.keys) {
            closeWindow(for: key)
        }
        desired = Dictionary(
            outputs.map { ($0.displayUUID ?? "name-\($0.name)", $0) },
            uniquingKeysWith: { first, _ in first }
        )
        openDesiredConnected()
        postDidChange()
    }

    /// 書類を閉じるときに呼ぶ。ウィンドウだけ閉じ、変更フラグは触らない。
    func shutDown() {
        for key in Array(controllers.keys) {
            closeWindow(for: key)
        }
    }

    // MARK: - Windows

    private func openWindow(for display: DisplayInfo) {
        guard controllers[display.key] == nil, let screen = display.screen,
              let output = desired[display.key]
        else { return }
        let controller = OutputWindowController(
            display: display,
            outputID: output.id,
            screen: screen,
            state: state,
            renderer: renderer
        )
        controllers[display.key] = controller
        controller.present()
    }

    private func closeWindow(for key: String) {
        controllers.removeValue(forKey: key)?.close()
    }

    private func openDesiredConnected() {
        for display in DisplayInfo.connected() where desired[display.key] != nil && controllers[display.key] == nil {
            // 再接続時は最新の名前とサイズで上書きする (ID は保持)
            desired[display.key] = display.asOutputDisplay(keeping: desired[display.key])
            openWindow(for: display)
        }
    }

    @objc private func screensDidChange(_ notification: Notification) {
        let connected = Dictionary(
            DisplayInfo.connected().map { ($0.key, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        for (key, controller) in controllers {
            if let display = connected[key], let screen = display.screen {
                controller.fit(to: screen)
            } else {
                // 抜かれたディスプレイの出力は閉じるが、desired には残して再接続時に復帰させる
                closeWindow(for: key)
            }
        }
        openDesiredConnected()
        postDidChange()
    }

    private func postDidChange() {
        NotificationCenter.default.post(name: Self.didChangeNotification, object: self)
    }
}

extension DisplayInfo {
    /// 保存と照合に使うキー。UUID が取れないディスプレイは ID で代用する。
    var key: String {
        uuid ?? "id-\(id)"
    }

    func asOutputDisplay(keeping existing: OutputDisplay?) -> OutputDisplay {
        OutputDisplay(
            id: existing?.id ?? UUID(),
            name: name,
            displayUUID: uuid,
            pixelWidth: pixelWidth,
            pixelHeight: pixelHeight
        )
    }
}

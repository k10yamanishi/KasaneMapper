import AppKit
import KasaneCore

/// 1 つの書類に属する出力の集合。
///
/// 出力は「登録」と「表示中 (全画面ウィンドウが開いている)」を分けて持つ。
/// 登録はサーフェスの割り当て先として残り、表示は出力メニューでオン / オフする。
/// 表示中の出力は、ディスプレイが抜き差しされても再接続時に自動で復帰する。
@MainActor
final class OutputManager: NSObject {
    private let state: MappingState
    private let renderer: QuadRenderer
    /// key: `DisplayInfo.key`
    private var controllers: [String: OutputWindowController] = [:]
    /// 登録済みの出力。接続されていないディスプレイの分も含む。
    private var registered: [String: OutputDisplay] = [:]

    /// ユーザー操作で出力の構成が変わったときに呼ばれる。書類の変更フラグに使う。
    var onChange: (@MainActor () -> Void)?
    /// `previewOutput` で一時的に値が変わったときに呼ばれる。OUTPUT ペインの再描画に使う。
    var onPreview: (@MainActor () -> Void)?
    private var hasPendingPreview = false
    /// Syphon サーバー名の前に付ける書類名。
    var documentName: String = "Kasane Mapper"
    /// 開いている出力を Syphon で配信するか。保存しない。
    var publishesSyphon = false {
        didSet {
            guard oldValue != publishesSyphon else { return }
            for (key, controller) in controllers {
                guard let output = registered[key] else { continue }
                controller.setSyphonPublishing(publishesSyphon, name: syphonName(for: output), device: renderer.device)
            }
            postDidChange()
        }
    }

    private func syphonName(for output: OutputDisplay) -> String {
        "\(documentName) – \(output.name)"
    }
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

    /// 表示中の出力があるか (閉じるメニューの有効判定)。
    var hasOutputs: Bool {
        !controllers.isEmpty || registered.values.contains { $0.isEnabled }
    }

    func isActive(_ display: DisplayInfo) -> Bool {
        controllers[display.key] != nil
    }

    func isEnabled(_ display: DisplayInfo) -> Bool {
        registered[display.key]?.isEnabled ?? false
    }

    func isRegistered(_ display: DisplayInfo) -> Bool {
        registered[display.key] != nil
    }

    /// 登録済みの出力を名前順に。
    var savedOutputs: [OutputDisplay] {
        registered.values.sorted { $0.name < $1.name }
    }

    /// つながっているディスプレイに対応する登録済みの出力。未登録なら nil。
    func output(for display: DisplayInfo) -> OutputDisplay? {
        registered[display.key]
    }

    /// 書類に保存する出力。タブを見ただけで自動登録されたもの (映していない、面の割り当てが無い、
    /// エッジブレンドが既定、名前もディスプレイのまま) は保存しない。つながっていない登録済みのものは残す。
    func outputsForSaving(referencedBy surfaces: [Surface]) -> [OutputDisplay] {
        let used = Set(surfaces.compactMap(\.outputID))
        let connected = DisplayInfo.connected()
        return savedOutputs.filter { output in
            if output.isEnabled || used.contains(output.id) || output.edgeBlend.isActive { return true }
            if let display = connected.first(where: { registered[$0.key]?.id == output.id }) {
                return display.name != output.name
            }
            return true
        }
    }

    func output(id: UUID) -> OutputDisplay? {
        registered.values.first { $0.id == id }
    }

    /// 出力ペインの枠と同じ縦横比 (幅 / 高さ)。出力が無い (「すべて」のタブ) なら 16:9。面を見た目どおりに回すために使う。
    func aspectRatio(of outputID: UUID?) -> Double {
        guard let output = outputID.flatMap({ output(id: $0) }), output.pixelWidth > 0, output.pixelHeight > 0 else { return 16.0 / 9.0 }
        return Double(output.pixelWidth) / Double(output.pixelHeight)
    }

    /// 登録済みの出力に対応するディスプレイがいまつながっているか。
    func isConnected(_ output: OutputDisplay) -> Bool {
        DisplayInfo.connected().contains { registered[$0.key]?.id == output.id }
    }

    /// 全画面ウィンドウを実際に開いているか (登録上オンでも、ディスプレイが無ければ開いていない)。
    func isProjecting(_ output: OutputDisplay) -> Bool {
        controllers.values.contains { $0.outputID == output.id }
    }

    /// 出力を書類から外す。開いていれば閉じる。面の割り当ての付け替えは呼ぶ側 (MappingState) で行う。
    func unregister(id: UUID) {
        guard let key = registered.first(where: { $0.value.id == id })?.key else { return }
        closeWindow(for: key)
        registered.removeValue(forKey: key)
        didChange()
    }

    // MARK: - User actions

    /// 全画面ウィンドウのオン / オフ。未登録のディスプレイは登録してオンにする。
    func toggle(_ display: DisplayInfo) {
        if var output = registered[display.key] {
            output.isEnabled.toggle()
            registered[display.key] = output
            if output.isEnabled {
                openWindow(for: display)
            } else {
                closeWindow(for: display.key)
            }
        } else {
            registered[display.key] = display.asOutputDisplay(keeping: nil, isEnabled: true)
            openWindow(for: display)
        }
        didChange()
    }

    /// 登録済みの出力の設定 (エッジブレンドなど) を確定する。
    /// `previewOutput` で変えた分が残っていれば、値が同じでも変更通知を送る。
    func updateOutput(id: UUID, _ change: (inout OutputDisplay) -> Void) {
        let changed = apply(id: id, change)
        guard changed || hasPendingPreview else { return }
        hasPendingPreview = false
        didChange()
    }

    /// スライダーのドラッグ中などの一時的な変更。出力ウィンドウと OUTPUT ペインにはすぐ反映するが、
    /// 書類の変更フラグやポップアップの作り直しを伴う通知は確定 (`updateOutput`) までまとめる。
    func previewOutput(id: UUID, _ change: (inout OutputDisplay) -> Void) {
        guard apply(id: id, change) else { return }
        hasPendingPreview = true
        onPreview?()
    }

    private func apply(id: UUID, _ change: (inout OutputDisplay) -> Void) -> Bool {
        guard let key = registered.first(where: { $0.value.id == id })?.key, var output = registered[key] else { return false }
        change(&output)
        guard output != registered[key] else { return false }
        registered[key] = output
        controllers[key]?.apply(edgeBlend: output.edgeBlend, brightness: output.brightness)
        controllers[key]?.apply(name: output.name)
        return true
    }

    /// 割り当て先として登録だけする (ウィンドウは開かない)。登録済みならそれを返す。
    @discardableResult
    func register(_ display: DisplayInfo) -> OutputDisplay {
        if let existing = registered[display.key] {
            return existing
        }
        let output = display.asOutputDisplay(keeping: nil, isEnabled: false)
        registered[display.key] = output
        didChange()
        return output
    }

    /// 全てのウィンドウを閉じる。登録は残す。
    func closeAll() {
        guard hasOutputs else { return }
        for key in Array(controllers.keys) {
            closeWindow(for: key)
        }
        for (key, var output) in registered where output.isEnabled {
            output.isEnabled = false
            registered[key] = output
        }
        didChange()
    }

    // MARK: - Persistence

    /// 保存データから復元する。変更フラグは立てない。
    func restore(_ outputs: [OutputDisplay]) {
        for key in Array(controllers.keys) {
            closeWindow(for: key)
        }
        registered = Dictionary(
            outputs.map { ($0.displayUUID ?? "name-\($0.name)", $0) },
            uniquingKeysWith: { first, _ in first }
        )
        openEnabledConnected()
        postDidChange()
    }

    /// 書類を閉じるときに呼ぶ。ウィンドウだけ閉じ、変更フラグは触らない。
    func shutDown() {
        for key in Array(controllers.keys) {
            closeWindow(for: key)
        }
    }

    // MARK: - Choices (ポップアップやメニューの選択肢)

    struct Choice: Identifiable, Hashable {
        /// "all" | "output:<uuid>" | "display:<display key>"
        let key: String
        let title: String
        var id: String { key }
    }

    /// 「すべての出力」+ 登録済みの出力 + 未登録の接続中ディスプレイ。
    func choices() -> [Choice] {
        var list = [Choice(key: "all", title: L("All Outputs"))]
        for output in savedOutputs {
            var title = "\(output.name)  \(output.pixelWidth)×\(output.pixelHeight)"
            if !output.isEnabled {
                title += "  " + L("(off)")
            }
            list.append(Choice(key: "output:\(output.id.uuidString)", title: title))
        }
        for display in DisplayInfo.connected() where !isRegistered(display) {
            list.append(Choice(key: "display:\(display.key)", title: "\(display.name)  \(display.pixelWidth)×\(display.pixelHeight)"))
        }
        return list
    }

    func choiceKey(for outputID: UUID?) -> String {
        guard let outputID else { return "all" }
        return "output:\(outputID.uuidString)"
    }

    /// 選択肢を出力 ID に解決する。未登録のディスプレイはここで登録する。
    func outputID(forChoiceKey key: String) -> UUID? {
        if key.hasPrefix("output:"), let id = UUID(uuidString: String(key.dropFirst("output:".count))) {
            return id
        }
        if key.hasPrefix("display:") {
            let displayKey = String(key.dropFirst("display:".count))
            if let display = DisplayInfo.connected().first(where: { $0.key == displayKey }) {
                return register(display).id
            }
        }
        return nil
    }

    // MARK: - Windows

    private func openWindow(for display: DisplayInfo) {
        guard controllers[display.key] == nil, let screen = display.screen,
              let output = registered[display.key]
        else { return }
        let controller = OutputWindowController(
            display: display,
            outputID: output.id,
            screen: screen,
            state: state,
            renderer: renderer
        )
        controllers[display.key] = controller
        controller.apply(edgeBlend: output.edgeBlend, brightness: output.brightness)
        controller.apply(name: output.name)
        if publishesSyphon {
            controller.setSyphonPublishing(true, name: syphonName(for: output), device: renderer.device)
        }
        controller.present()
    }

    private func closeWindow(for key: String) {
        controllers.removeValue(forKey: key)?.close()
    }

    private func openEnabledConnected() {
        for display in DisplayInfo.connected() {
            guard let output = registered[display.key], output.isEnabled, controllers[display.key] == nil else { continue }
            // 再接続時は最新の名前とサイズで上書きする (ID は保持)
            registered[display.key] = display.asOutputDisplay(keeping: output, isEnabled: true)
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
                // 抜かれたディスプレイのウィンドウは閉じるが、登録と表示中の状態は残して再接続時に復帰させる
                closeWindow(for: key)
            }
        }
        openEnabledConnected()
        postDidChange()
    }

    private func didChange() {
        onChange?()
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

    /// 既存の出力があれば、ID に加えてユーザーが付けた名前とエッジブレンドも引き継ぐ (再接続で消えないように)。
    func asOutputDisplay(keeping existing: OutputDisplay?, isEnabled: Bool) -> OutputDisplay {
        OutputDisplay(
            id: existing?.id ?? UUID(),
            name: existing?.name ?? name,
            displayUUID: uuid,
            pixelWidth: pixelWidth,
            pixelHeight: pixelHeight,
            isEnabled: isEnabled,
            edgeBlend: existing?.edgeBlend ?? .none
        )
    }
}

import AppKit
import KasaneCore
import UniformTypeIdentifiers

/// `.kasane` 書類。JSON (`MappingProject`) として保存する。
///
/// メディアは書類からの相対パスで参照する。Undo と変更フラグは NSDocument の仕組みに載せる。
@MainActor
final class KasaneDocument: NSDocument {
    static let projectType = "com.kasanemapper.project"

    let state: MappingState
    let outputManager: OutputManager

    private var isLoading = false
    private var loadWarnings: [String] = []
    private var pendingOutputs: [OutputDisplay]?
    /// 保存先。`writeSafely` の中でだけ有効で、相対パスの基準に使う。
    private var pendingSaveURL: URL?

    override init() {
        let services = AppServices.shared!
        state = MappingState(initialSource: services.testPatternSource)
        outputManager = OutputManager(state: state, renderer: services.renderer)
        super.init()

        state.undoManager = undoManager
        state.onNonUndoableChange = { [weak self] in
            guard let self, !self.isLoading else { return }
            self.updateChangeCount(.changeDone)
        }
        outputManager.onChange = { [weak self] in
            guard let self, !self.isLoading else { return }
            self.updateChangeCount(.changeDone)
        }
    }

    override class var autosavesInPlace: Bool { false }

    // MARK: - Windows

    override func makeWindowControllers() {
        addWindowController(MainWindowController(document: self))
        // 出力ウィンドウはメインウィンドウが用意できてから開く
        if let outputs = pendingOutputs {
            pendingOutputs = nil
            outputManager.restore(outputs)
        }
        showLoadWarningsIfNeeded()
    }

    override func close() {
        outputManager.shutDown()
        state.source.stop()
        super.close()
    }

    // MARK: - Reading & writing
    //
    // NSDocument はこれらを nonisolated で宣言している (非同期保存に備えるため)。
    // このアプリは同期保存だけを使うので、実際にはメインスレッドで呼ばれる。
    // そのため中身は MainActor.assumeIsolated で書類の状態に触る。

    override nonisolated func read(from url: URL, ofType typeName: String) throws {
        let data = try Data(contentsOf: url)
        let project = try MappingProject.decode(json: data)
        MainActor.assumeIsolated {
            applyLoadedProject(project, from: url)
        }
    }

    private func applyLoadedProject(_ project: MappingProject, from url: URL) {
        isLoading = true
        defer { isLoading = false }

        loadWarnings = ProjectSnapshot.apply(
            project,
            to: state,
            relativeTo: url.deletingLastPathComponent(),
            services: AppServices.shared
        )

        if windowControllers.isEmpty {
            pendingOutputs = project.outputs
        } else {
            // Revert のときはウィンドウが既にあるのでその場で復元する
            outputManager.restore(project.outputs)
            showLoadWarningsIfNeeded()
        }
    }

    override nonisolated func writeSafely(to url: URL, ofType typeName: String, for saveOperation: NSDocument.SaveOperationType) throws {
        MainActor.assumeIsolated { pendingSaveURL = url }
        defer { MainActor.assumeIsolated { pendingSaveURL = nil } }
        try super.writeSafely(to: url, ofType: typeName, for: saveOperation)
    }

    override nonisolated func write(to url: URL, ofType typeName: String) throws {
        let data = try MainActor.assumeIsolated { try projectData(savingTo: url) }
        try data.write(to: url, options: .atomic)
    }

    /// NSDocument は一時ファイルに書いてから置き換えるので、相対パスの基準は本来の保存先にする。
    private func projectData(savingTo temporaryURL: URL) throws -> Data {
        let destination = pendingSaveURL ?? fileURL ?? temporaryURL
        let project = ProjectSnapshot.makeProject(
            name: destination.deletingPathExtension().lastPathComponent,
            state: state,
            outputs: outputManager,
            relativeTo: destination.deletingLastPathComponent()
        )
        return try project.encodedJSON()
    }

    private func showLoadWarningsIfNeeded() {
        guard !loadWarnings.isEmpty, let window = windowControllers.first?.window else { return }
        let alert = NSAlert()
        alert.messageText = "一部の内容を読み込めませんでした"
        alert.informativeText = loadWarnings.joined(separator: "\n")
        alert.alertStyle = .warning
        loadWarnings = []
        alert.beginSheetModal(for: window)
    }

    // MARK: - Sources

    func loadVideo(url: URL) {
        do {
            state.source = try VideoSource(url: url, device: AppServices.shared.device)
        } catch {
            presentError(error)
        }
    }

    func connectSyphon(serverDescription: [String: Any]) {
        guard let source = SyphonSource(serverDescription: serverDescription, device: AppServices.shared.device) else {
            let alert = NSAlert()
            alert.messageText = "Syphon サーバーに接続できませんでした"
            alert.informativeText = SyphonSource.displayName(for: serverDescription)
            alert.alertStyle = .warning
            if let window = windowControllers.first?.window {
                alert.beginSheetModal(for: window)
            } else {
                alert.runModal()
            }
            return
        }
        state.source = source
    }

    // MARK: - Actions (responder chain)

    @objc func importVideo(_ sender: Any?) {
        let panel = NSOpenPanel()
        panel.title = "動画を読み込む"
        panel.allowedContentTypes = [.movie]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            loadVideo(url: url)
        }
    }

    @objc func useTestPattern(_ sender: Any?) {
        state.source = AppServices.shared.testPatternSource
    }

    @objc func togglePlayback(_ sender: Any?) {
        state.togglePlayback()
    }

    @objc func toggleFlip(_ sender: Any?) {
        state.toggleFlip()
    }

    @objc func closeAllOutputs(_ sender: Any?) {
        outputManager.closeAll()
    }

    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        if item.action == #selector(toggleFlip(_:)), let menuItem = item as? NSMenuItem {
            menuItem.state = state.flipVertically ? .on : .off
        }
        if item.action == #selector(closeAllOutputs(_:)) {
            return outputManager.hasOutputs
        }
        return super.validateUserInterfaceItem(item)
    }
}

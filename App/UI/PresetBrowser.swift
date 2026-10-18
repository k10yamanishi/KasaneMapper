import AppKit
import SwiftUI
import KasaneCore

/// 素材 > プリセット映像 > 一覧から選ぶ…。同梱のプリセットを見本の絵で並べ、クリックで選択中の面に貼る。
///
/// 書類のウィンドウの横に浮かべておき、続けてクリックして試せる。同じ面で続けて選ぶと前に試したものと差し替わる
/// (`KasaneDocument.applyPreset(_:after:)`)。パネルはキーにならないので、書類のウィンドウが前面のまま (Delete や ⌘Z も書類に効く)。
@MainActor
final class PresetBrowserWindowController: NSWindowController {
    static let shared = PresetBrowserWindowController()

    private let model = PresetBrowserModel()
    private var trial: KasaneDocument.PresetTrial?
    private weak var trialDocument: KasaneDocument?

    private init() {
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 720, height: 560),
            styleMask: [.titled, .closable, .resizable, .utilityWindow],
            backing: .buffered,
            defer: false
        )
        panel.title = L("Preset Visuals")
        panel.isFloatingPanel = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.hidesOnDeactivate = true
        #if DEBUG
        // 背面のまま自動で確かめるとき (-KasaneDebugScreen) は、アプリが背面でもパネルを隠さない
        if DebugScreenPinning.screenName != nil {
            panel.hidesOnDeactivate = false
        }
        #endif
        panel.minSize = NSSize(width: 380, height: 300)
        super.init(window: panel)
        let model = model
        let hosting = NSHostingController(rootView: PresetBrowserView(model: model) { [weak self] preset in
            self?.apply(preset)
        })
        // 中身の大きさでパネルを縮めない (見本を並べる幅はパネルに合わせる)
        hosting.sizingOptions = []
        // 中身を入れるとパネルがその大きさに縮むので、大きさを決めてから位置の保存名を付ける (前回の位置と大きさがあれば戻る)
        panel.contentViewController = hosting
        panel.setContentSize(NSSize(width: 720, height: 560))
        panel.center()
        windowFrameAutosaveName = "PresetBrowser"
        panel.setFrameUsingName("PresetBrowser")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    func show() {
        model.message = nil
        showWindow(nil)
        window?.orderFront(nil)
    }

    private func apply(_ preset: ShaderPreset) {
        guard let document = NSDocumentController.shared.currentDocument as? KasaneDocument,
              let result = document.applyPreset(preset, after: trialDocument === document ? trial : nil)
        else {
            model.message = L("Select a surface first.")
            return
        }
        trial = result
        trialDocument = document
        model.applied = preset.id
        model.message = nil
    }
}

@MainActor
@Observable
final class PresetBrowserModel {
    /// カーソルを乗せているプリセット (説明を下に出す)。
    var hovered: ShaderPreset.ID?
    /// 最後に貼ったプリセット (枠で示す)。
    var applied: ShaderPreset.ID?
    /// 貼れなかったときの案内。
    var message: String?
}

private struct PresetBrowserView: View {
    let model: PresetBrowserModel
    let apply: (ShaderPreset) -> Void

    private let columns = [GridItem(.adaptive(minimum: 150, maximum: 220), spacing: 12)]

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12, pinnedViews: [.sectionHeaders]) {
                    ForEach(ISFShader.PresetGroup.allCases, id: \.self) { group in
                        Section {
                            LazyVGrid(columns: columns, spacing: 12) {
                                ForEach(ShaderPresets.presets(in: group)) { preset in
                                    PresetTile(preset: preset, isApplied: model.applied == preset.id) {
                                        apply(preset)
                                    }
                                    .onHover { inside in
                                        if inside {
                                            model.hovered = preset.id
                                        } else if model.hovered == preset.id {
                                            model.hovered = nil
                                        }
                                    }
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.bottom, 8)
                        } header: {
                            Text(verbatim: ShaderPresets.title(of: group))
                                .font(.headline)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(.bar)
                        }
                    }
                }
            }
            Divider()
            footer
                .frame(maxWidth: .infinity, minHeight: 52, alignment: .topLeading)
                .padding(10)
        }
    }

    /// 乗せているプリセット (無ければ最後に貼ったもの) の説明。
    @ViewBuilder
    private var footer: some View {
        let shown = (model.hovered ?? model.applied).flatMap { id in ShaderPresets.all.first { $0.id == id } }
        VStack(alignment: .leading, spacing: 4) {
            if let message = model.message {
                Label(message, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
            }
            if let shown {
                Text(verbatim: shown.title)
                    .font(.callout.bold())
                Text(verbatim: shown.description)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Click a preset to put it on the selected surface. Click another one to swap it. Effects apply to what was on the surface before.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct PresetTile: View {
    let preset: ShaderPreset
    let isApplied: Bool
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                Group {
                    if let image = preset.thumbnail {
                        Image(nsImage: image)
                            .resizable()
                            .aspectRatio(16 / 9, contentMode: .fit)
                    } else {
                        Rectangle()
                            .fill(.quaternary)
                            .aspectRatio(16 / 9, contentMode: .fit)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay {
                    RoundedRectangle(cornerRadius: 6)
                        .strokeBorder(isApplied ? Color.accentColor : Color.primary.opacity(isHovered ? 0.5 : 0.12), lineWidth: isApplied ? 3 : 1)
                }
                Text(verbatim: preset.title)
                    .font(.callout)
                    .lineLimit(1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(preset.description)
    }
}

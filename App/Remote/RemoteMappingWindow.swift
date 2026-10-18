import AppKit
import KasaneCore
import SwiftUI

/// 出力 > MIDI / OSC の割り当て…。操作の一覧から「ラーン」を押し、機器のボタンやつまみを動かすと割り当たる。
@MainActor
final class RemoteMappingWindowController: NSWindowController {
    static let shared = RemoteMappingWindowController()

    private init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 600),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = L("MIDI / OSC Mapping")
        window.minSize = NSSize(width: 520, height: 360)
        let hosting = NSHostingView(rootView: RemoteMappingView())
        // 一覧の高さでウィンドウが伸びないように、大きさは SwiftUI から受け取らない (最小の大きさはウィンドウ側で決める)
        hosting.sizingOptions = []
        window.contentView = hosting
        window.setContentSize(NSSize(width: 640, height: 600))
        window.center()
        window.setFrameAutosaveName("RemoteMapping")
        window.isReleasedWhenClosed = false
        super.init(window: window)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    func show() {
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }
}

/// 割り当てられる操作。住所は OSC と同じ。
private struct RemoteTarget: Identifiable {
    var id: String { address }
    let title: String
    let address: String
}

private struct RemoteTargetSection: Identifiable {
    var id: String { title }
    let title: String
    let targets: [RemoteTarget]
}

private struct RemoteMappingView: View {
    /// 一覧を作る書類 (最前面の書類)。
    @State private var document: KasaneDocument? = RemoteCommands.document
    private let hub = RemoteHub.shared

    var body: some View {
        // 面やシーンが増えたら一覧も変える
        let _ = document?.observation.revision
        let _ = hub.settingsRevision
        VStack(alignment: .leading, spacing: 10) {
            header
            if sections.isEmpty {
                ContentUnavailableView("No Document Open", systemImage: "doc")
            } else {
                List {
                    ForEach(sections) { section in
                        Section(section.title) {
                            ForEach(section.targets) { target in
                                row(for: target)
                            }
                        }
                    }
                }
                .listStyle(.inset)
            }
        }
        .padding(.top, 12)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeMainNotification)) { _ in
            if let current = RemoteCommands.document {
                document = current
            }
        }
        .onDisappear { hub.cancelLearning() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 18) {
                Toggle("Accept MIDI", isOn: Binding(get: { hub.isMIDIEnabled }, set: { hub.isMIDIEnabled = $0 }))
                Toggle(String(format: L("Accept OSC (port %lld)"), Int(RemoteHub.oscPort)), isOn: Binding(get: { hub.isOSCEnabled }, set: { hub.isOSCEnabled = $0 }))
                Spacer()
                Button("Reset to Default MIDI Layout") { hub.resetMappings() }
            }
            Text("Press Learn on an item, then press a key or move a knob on the MIDI controller, or send an OSC message (for example from TouchOSC). The address under each item can also be sent over OSC as is.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Image(systemName: "dot.radiowaves.left.and.right")
                    .foregroundStyle(.secondary)
                Text(hub.lastReceived.map { String(format: L("Last received: %@"), $0) } ?? L("Nothing received yet"))
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                if let error = hub.lastError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
        }
        .padding(.horizontal, 16)
    }

    private func row(for target: RemoteTarget) -> some View {
        let triggers = hub.mappings.triggers(for: target.address)
        let isLearning = hub.learningAddress == target.address
        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(target.title)
                Text(target.address)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            Spacer()
            ForEach(triggers, id: \.self) { trigger in
                Text(RemoteHub.describe(trigger))
                    .font(.caption.monospaced())
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.accentColor.opacity(0.18)))
            }
            if isLearning {
                ProgressView()
                    .controlSize(.small)
                Button("Cancel") { hub.cancelLearning() }
            } else {
                Button("Learn") { hub.beginLearning(address: target.address) }
                    .disabled(!hub.isMIDIEnabled && !hub.isOSCEnabled)
                    .help("Assign the next MIDI key / knob or OSC message to this item")
            }
            Button {
                hub.clearMapping(address: target.address)
            } label: {
                Label("Remove Assignment", systemImage: "xmark.circle")
                    .labelStyle(.iconOnly)
            }
            .buttonStyle(.borderless)
            .disabled(triggers.isEmpty)
            .help("Remove Assignment")
        }
        .padding(.vertical, 2)
    }

    private var sections: [RemoteTargetSection] {
        guard let document else { return [] }
        let state = document.state
        /// 名前はそのまま住所に入れる (読みやすさのため)。区切りの "/" と "%" だけはエスケープする。
        func escaped(_ name: String) -> String {
            name.replacingOccurrences(of: "%", with: "%25").replacingOccurrences(of: "/", with: "%2F")
        }
        var result: [RemoteTargetSection] = []
        let scenes = state.scenes.enumerated().map { index, scene in
            RemoteTarget(title: "\(index + 1). \(scene.name)", address: "/scene/\(index + 1)")
        }
        if !scenes.isEmpty {
            result.append(RemoteTargetSection(title: L("Scenes"), targets: scenes))
        }
        result.append(RemoteTargetSection(title: L("Show"), targets: [
            RemoteTarget(title: L("Blackout"), address: "/blackout"),
            RemoteTarget(title: L("Show Alignment Pattern"), address: "/pattern"),
            RemoteTarget(title: L("Show Controls in Output"), address: "/controls"),
            RemoteTarget(title: L("Play / Pause"), address: "/playpause"),
            RemoteTarget(title: L("Brightness (All Outputs)"), address: "/brightness"),
        ]))
        let outputs = document.outputManager.savedOutputs.map { output in
            RemoteTarget(title: String(format: L("%@ Brightness"), output.name), address: "/output/\(escaped(output.name))/brightness")
        }
        if !outputs.isEmpty {
            result.append(RemoteTargetSection(title: L("Outputs"), targets: outputs))
        }
        let surfaces = state.surfaces.reversed().flatMap { surface in
            [
                RemoteTarget(title: String(format: L("%@ Opacity"), surface.name), address: "/surface/\(escaped(surface.name))/opacity"),
                RemoteTarget(title: String(format: L("%@ Visible"), surface.name), address: "/surface/\(escaped(surface.name))/visible"),
            ]
        }
        if !surfaces.isEmpty {
            result.append(RemoteTargetSection(title: L("Surfaces"), targets: surfaces))
        }
        return result
    }
}

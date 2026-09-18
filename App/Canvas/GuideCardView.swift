import AppKit

/// 出力ペインに重ねる初回ガイド。新規書類で最初の操作までの 3 手順を示す。クリックで消える。
@MainActor
final class GuideCardView: NSView {
    var onDismiss: (@MainActor () -> Void)?
    private let label = NSTextField(wrappingLabelWithString: "")
    private let inset: CGFloat = 14

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 10
        layer?.borderWidth = 1
        label.stringValue = L("1. Choose a projector in the Output menu\n2. Drag the corners to fit the projection\n3. Press ⌘I to import a video or image")
        label.font = .systemFont(ofSize: 13)
        label.textColor = .labelColor
        label.isSelectable = false
        addSubview(label)
        updateColors()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateColors()
    }

    private func updateColors() {
        layer?.backgroundColor = NSColor.windowBackgroundColor.withAlphaComponent(0.92).cgColor
        layer?.borderColor = NSColor.separatorColor.cgColor
    }

    /// 幅を決めたときの高さ。
    func preferredSize(width: CGFloat) -> NSSize {
        let textWidth = width - inset * 2
        let height = label.sizeThatFits(NSSize(width: textWidth, height: .greatestFiniteMagnitude)).height
        return NSSize(width: width, height: height + inset * 2)
    }

    override func layout() {
        super.layout()
        label.frame = bounds.insetBy(dx: inset, dy: inset)
    }

    override func mouseDown(with event: NSEvent) {
        onDismiss?()
    }
}

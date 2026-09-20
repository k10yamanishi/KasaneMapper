import AppKit

/// キャンバスの隅に重ねる小さな状態表示 (カーソルの座標、ズーム率)。
@MainActor
final class StatusPillView: NSView {
    private let label = NSTextField(labelWithString: "")
    private let inset = NSSize(width: 8, height: 3)

    var text: String = "" {
        didSet {
            guard oldValue != text else { return }
            label.stringValue = text
            isHidden = text.isEmpty
            superview?.needsLayout = true
        }
    }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 6
        label.font = .monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        label.textColor = .secondaryLabelColor
        addSubview(label)
        isHidden = true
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
        layer?.backgroundColor = NSColor.windowBackgroundColor.withAlphaComponent(0.85).cgColor
    }

    var preferredSize: NSSize {
        let size = label.fittingSize
        return NSSize(width: size.width + inset.width * 2, height: size.height + inset.height * 2)
    }

    override func layout() {
        super.layout()
        label.frame = bounds.insetBy(dx: inset.width, dy: inset.height)
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

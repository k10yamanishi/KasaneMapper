import AppKit

/// キャンバスの上に見出しを付けたペイン。Input / Output の区別に使う。
@MainActor
final class PaneViewController: NSViewController {
    private let headerTitle: String
    private let canvas: NSView

    init(title: String, canvas: NSView) {
        self.headerTitle = title
        self.canvas = canvas
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func loadView() {
        let container = NSView()

        let header = NSTextField(labelWithString: headerTitle)
        header.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold)
        header.textColor = .secondaryLabelColor
        header.translatesAutoresizingMaskIntoConstraints = false

        canvas.translatesAutoresizingMaskIntoConstraints = false

        container.addSubview(header)
        container.addSubview(canvas)

        NSLayoutConstraint.activate([
            header.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 10),
            header.topAnchor.constraint(equalTo: container.topAnchor, constant: 6),
            header.heightAnchor.constraint(equalToConstant: 16),

            canvas.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 6),
            canvas.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            canvas.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            canvas.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])

        view = container
    }
}

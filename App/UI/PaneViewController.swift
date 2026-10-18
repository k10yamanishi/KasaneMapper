import AppKit

/// キャンバスの上に見出しを付けたペイン。Input / Output の区別に使う。
@MainActor
final class PaneViewController: NSViewController {
    private let headerTitle: String
    private let canvas: NSView
    private let accessory: NSView?

    /// - Parameter accessory: 見出しの右端に置く部品 (出力の選択など)。
    init(title: String, canvas: NSView, accessory: NSView? = nil) {
        self.headerTitle = title
        self.canvas = canvas
        self.accessory = accessory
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

        // ウィンドウは中身がツールバーの下まで伸びる設定なので、見出しは safe area (ツールバーの下端) から置く
        let safeTop = container.safeAreaLayoutGuide.topAnchor
        var constraints = [
            header.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 10),
            header.centerYAnchor.constraint(equalTo: safeTop, constant: 14),

            canvas.topAnchor.constraint(equalTo: safeTop, constant: 28),
            canvas.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            canvas.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            canvas.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ]

        if let accessory {
            accessory.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(accessory)
            constraints += [
                accessory.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -8),
                accessory.centerYAnchor.constraint(equalTo: header.centerYAnchor),
                accessory.leadingAnchor.constraint(greaterThanOrEqualTo: header.trailingAnchor, constant: 8),
            ]
        }

        NSLayoutConstraint.activate(constraints)
        view = container
    }
}

import AppKit
import AVFoundation
import KasaneCore

/// カメラ画像を等倍比で表示し、クリックした位置 (画像の画素) を返す。打った点は番号付きで描く。
@MainActor
final class CalibrationImageView: NSView {
    var image: CGImage? {
        didSet { needsDisplay = true }
    }
    var points: [CGPoint] = [] {
        didSet { needsDisplay = true }
    }
    var onClick: (@MainActor (CGPoint) -> Void)?

    private var imageRect: CGRect {
        guard let image, bounds.width > 0, bounds.height > 0 else { return .zero }
        let scale = min(bounds.width / CGFloat(image.width), bounds.height / CGFloat(image.height))
        let size = CGSize(width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
        return CGRect(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2, width: size.width, height: size.height)
    }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.setFill()
        bounds.fill()
        guard let image, let context = NSGraphicsContext.current?.cgContext else { return }
        let rect = imageRect
        context.saveGState()
        // isFlipped なので画像は上下を戻して描く
        context.translateBy(x: rect.minX, y: rect.maxY)
        context.scaleBy(x: 1, y: -1)
        context.draw(image, in: CGRect(origin: .zero, size: rect.size))
        context.restoreGState()
        for (index, point) in points.enumerated() {
            let view = CGPoint(x: rect.minX + point.x / CGFloat(image.width) * rect.width, y: rect.minY + point.y / CGFloat(image.height) * rect.height)
            NSColor.systemOrange.setStroke()
            let path = NSBezierPath(ovalIn: CGRect(x: view.x - 6, y: view.y - 6, width: 12, height: 12))
            path.lineWidth = 2
            path.stroke()
            let label = NSAttributedString(string: "\(index + 1)", attributes: [.foregroundColor: NSColor.systemOrange, .font: NSFont.boldSystemFont(ofSize: 12)])
            label.draw(at: CGPoint(x: view.x + 8, y: view.y - 8))
        }
    }

    override func mouseDown(with event: NSEvent) {
        guard let image else { return }
        let rect = imageRect
        let location = convert(event.locationInWindow, from: nil)
        guard rect.contains(location) else { return }
        let x = (location.x - rect.minX) / rect.width * CGFloat(image.width)
        let y = (location.y - rect.minY) / rect.height * CGFloat(image.height)
        onClick?(CGPoint(x: x, y: y))
    }
}

/// 出力 > カメラで四隅を合わせる…。
///
/// 1. カメラと出力を選び「パターンを投影して撮影」。出力に縞が順に映り、カメラで撮って画素の対応を復元する。
/// 2. カメラ画像で投影したい物の四隅をクリックすると、その位置に届いているプロジェクター座標が分かる。
/// 3. 「選択中の面の四隅に適用」で面の四隅がそこへ動く。
@MainActor
final class CalibrationWindowController: NSWindowController {
    private let state: MappingState
    private let outputs: OutputManager

    private let cameraPopUp = NSPopUpButton()
    private let outputPopUp = NSPopUpButton()
    private let startButton = NSButton()
    private let applyButton = NSButton()
    private let clearButton = NSButton()
    private let statusLabel = NSTextField(wrappingLabelWithString: "")
    private let imageView = CalibrationImageView()

    private var camera: CameraSource?
    private var task: Task<Void, Never>?
    private var result: CalibrationSession.Result?
    private var clickedPoints: [CGPoint] = []
    private var projectorPoints: [(x: Int, y: Int)] = []

    init(state: MappingState, outputs: OutputManager) {
        self.state = state
        self.outputs = outputs
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 760, height: 640), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.title = L("Calibrate Corners with Camera")
        window.center()
        super.init(window: window)
        window.delegate = self
        buildUI()
        reloadChoices()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    private func buildUI() {
        guard let content = window?.contentView else { return }
        let cameraLabel = NSTextField(labelWithString: L("Camera"))
        let outputLabel = NSTextField(labelWithString: L("Output"))
        startButton.title = L("Project Patterns and Capture")
        startButton.bezelStyle = .rounded
        startButton.target = self
        startButton.action = #selector(start(_:))
        applyButton.title = L("Apply to Selected Surface")
        applyButton.bezelStyle = .rounded
        applyButton.target = self
        applyButton.action = #selector(apply(_:))
        applyButton.isEnabled = false
        clearButton.title = L("Clear Points")
        clearButton.bezelStyle = .rounded
        clearButton.target = self
        clearButton.action = #selector(clearPoints(_:))
        clearButton.isEnabled = false
        statusLabel.stringValue = L("Point the camera at the projected area, keep it still and the room dark, then start.")
        statusLabel.textColor = .secondaryLabelColor

        let controls = NSStackView(views: [cameraLabel, cameraPopUp, outputLabel, outputPopUp, startButton])
        controls.orientation = .horizontal
        controls.spacing = 8
        let actions = NSStackView(views: [clearButton, applyButton])
        actions.orientation = .horizontal
        actions.spacing = 8
        let column = NSStackView(views: [controls, statusLabel, imageView, actions])
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = 10
        column.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
        column.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(column)
        NSLayoutConstraint.activate([
            column.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            column.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            column.topAnchor.constraint(equalTo: content.topAnchor),
            column.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            imageView.widthAnchor.constraint(equalTo: column.widthAnchor, constant: -32),
            statusLabel.widthAnchor.constraint(equalTo: column.widthAnchor, constant: -32),
        ])
        imageView.setContentHuggingPriority(.defaultLow, for: .vertical)
        imageView.onClick = { [weak self] point in self?.addPoint(point) }
    }

    private func reloadChoices() {
        cameraPopUp.removeAllItems()
        for device in CameraSource.availableDevices {
            cameraPopUp.addItem(withTitle: device.localizedName)
            cameraPopUp.lastItem?.representedObject = device
        }
        outputPopUp.removeAllItems()
        for output in outputs.savedOutputs where outputs.isProjecting(output) {
            outputPopUp.addItem(withTitle: "\(output.name)  \(output.pixelWidth)×\(output.pixelHeight)")
            outputPopUp.lastItem?.representedObject = output.id
        }
        if outputPopUp.numberOfItems == 0 {
            outputPopUp.addItem(withTitle: L("(turn on an output first)"))
            outputPopUp.lastItem?.isEnabled = false
        }
        startButton.isEnabled = cameraPopUp.numberOfItems > 0 && outputPopUp.selectedItem?.representedObject != nil
    }

    // MARK: - Actions

    @objc private func start(_ sender: Any?) {
        guard task == nil else {
            task?.cancel()
            return
        }
        guard let device = cameraPopUp.selectedItem?.representedObject as? AVCaptureDevice,
              let outputID = outputPopUp.selectedItem?.representedObject as? UUID,
              let output = outputs.output(id: outputID),
              let controller = outputs.windowController(forOutputID: outputID)
        else {
            statusLabel.stringValue = L("Turn on the output first (menu at the right of the Output pane header).")
            return
        }
        clearPoints(nil)
        result = nil
        startButton.title = L("Cancel")
        task = Task { [weak self] in
            guard let self else { return }
            defer {
                self.task = nil
                self.startButton.title = L("Project Patterns and Capture")
                self.camera?.stop()
                self.camera = nil
            }
            guard await CameraSource.requestAccess() else {
                self.statusLabel.stringValue = L("Camera access was denied.")
                return
            }
            do {
                let camera = try CameraSource(device: device, metalDevice: AppServices.shared.device)
                self.camera = camera
                self.statusLabel.stringValue = L("Waiting for the camera…")
                try await Task.sleep(for: .milliseconds(800))
                let session = CalibrationSession(camera: camera, output: controller, projectorWidth: output.pixelWidth, projectorHeight: output.pixelHeight)
                let result = try await session.run { [weak self] step, total in
                    self?.statusLabel.stringValue = String(format: L("Capturing %lld of %lld…"), step, total)
                }
                self.result = result
                self.imageView.image = result.cgImage()
                let covered = result.projectorX.filter { $0 >= 0 }.count
                self.statusLabel.stringValue = String(format: L("Done (%lld%% of the camera image sees the projector). Click the 4 corners of the object in the camera image: top-left, top-right, bottom-right, bottom-left."), covered * 100 / max(result.projectorX.count, 1))
                self.clearButton.isEnabled = true
            } catch is CancellationError {
                self.statusLabel.stringValue = L("Calibration was cancelled.")
            } catch {
                self.statusLabel.stringValue = error.localizedDescription
            }
        }
    }

    private func addPoint(_ point: CGPoint) {
        guard let result, clickedPoints.count < 4 else { return }
        guard let projector = result.projectorPoint(atCameraX: Int(point.x), y: Int(point.y)) else {
            statusLabel.stringValue = L("No projection reaches that point. Try a spot inside the projected area.")
            return
        }
        clickedPoints.append(point)
        projectorPoints.append(projector)
        imageView.points = clickedPoints
        let names = [L("top-left"), L("top-right"), L("bottom-right"), L("bottom-left")]
        if clickedPoints.count < 4 {
            statusLabel.stringValue = String(format: L("Point %lld set (projector %lld, %lld). Next: %@"), clickedPoints.count, projector.x, projector.y, names[clickedPoints.count])
        } else {
            statusLabel.stringValue = L("All 4 corners set. Apply them to the selected surface.")
        }
        applyButton.isEnabled = clickedPoints.count == 4 && state.selectedSurface != nil
    }

    @objc private func clearPoints(_ sender: Any?) {
        clickedPoints = []
        projectorPoints = []
        imageView.points = []
        applyButton.isEnabled = false
    }

    @objc private func apply(_ sender: Any?) {
        guard let result, projectorPoints.count == 4, state.selectedSurface != nil else { return }
        let w = Double(result.projectorWidth), h = Double(result.projectorHeight)
        func ndc(_ p: (x: Int, y: Int)) -> SIMD2<Double> {
            SIMD2(Double(p.x) / w * 2 - 1, 1 - Double(p.y) / h * 2)
        }
        let quad = Quad(p0: ndc(projectorPoints[0]), p1: ndc(projectorPoints[1]), p2: ndc(projectorPoints[2]), p3: ndc(projectorPoints[3]))
        state.updateSelectedSurface(actionName: L("Calibrate with Camera")) { surface in
            if case .mesh(let mesh) = surface.shape {
                var reset = MeshWarp.fromQuad(quad, columns: mesh.columns, rows: mesh.rows, interpolation: mesh.interpolation)
                reset.boundaryOnly = mesh.boundaryOnly
                surface.shape = .mesh(reset)
            } else {
                surface.shape = .quad(quad)
            }
        }
        statusLabel.stringValue = L("Done. The corners were set from the camera.")
    }
}

extension CalibrationWindowController: NSWindowDelegate {
    func windowWillClose(_ notification: Notification) {
        task?.cancel()
        camera?.stop()
        camera = nil
    }
}

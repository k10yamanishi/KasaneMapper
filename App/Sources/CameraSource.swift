import AVFoundation
import CoreVideo
import Metal
import os

enum CameraSourceError: LocalizedError {
    case notAuthorized
    case deviceUnavailable(String)

    var errorDescription: String? {
        switch self {
        case .notAuthorized:
            return L("Camera access is not allowed. Enable it in System Settings > Privacy & Security > Camera.")
        case .deviceUnavailable(let name):
            return String(localized: "Camera not found: \(name)")
        }
    }
}

/// カメラの映像。取り込みは別スレッドで受け取り、描画時にテクスチャへ包む。
@MainActor
final class CameraSource: NSObject, TextureSource {
    let uniqueID: String
    let displayName: String
    let isLive = true
    private(set) var isPaused = false

    private let session = AVCaptureSession()
    private let output = AVCaptureVideoDataOutput()
    private let captureQueue = DispatchQueue(label: "kasane.camera.capture")
    private let textureCache: CVMetalTextureCache
    /// 最新のフレーム。取り込みスレッドが書き、メインスレッドが読む。
    private let latestBuffer = OSAllocatedUnfairLock(uncheckedState: nil as CVPixelBuffer?)
    private var lastTexture: MTLTexture?
    private var lastCVTexture: CVMetalTexture?
    private var lastBufferID: ObjectIdentifier?

    static var availableDevices: [AVCaptureDevice] {
        AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera, .external, .continuityCamera],
            mediaType: .video,
            position: .unspecified
        ).devices
    }

    static func requestAccess() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: return true
        case .notDetermined: return await AVCaptureDevice.requestAccess(for: .video)
        default: return false
        }
    }

    init(device: AVCaptureDevice, metalDevice: MTLDevice) throws {
        var cache: CVMetalTextureCache?
        guard CVMetalTextureCacheCreate(kCFAllocatorDefault, nil, metalDevice, nil, &cache) == kCVReturnSuccess, let cache else {
            throw VideoSourceError.textureCacheCreationFailed
        }
        textureCache = cache
        uniqueID = device.uniqueID
        displayName = device.localizedName
        super.init()

        let input = try AVCaptureDeviceInput(device: device)
        session.beginConfiguration()
        if session.canSetSessionPreset(.high) {
            session.sessionPreset = .high
        }
        guard session.canAddInput(input) else {
            session.commitConfiguration()
            throw CameraSourceError.deviceUnavailable(device.localizedName)
        }
        session.addInput(input)
        output.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferMetalCompatibilityKey as String: true,
        ]
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: captureQueue)
        guard session.canAddOutput(output) else {
            session.commitConfiguration()
            throw CameraSourceError.deviceUnavailable(device.localizedName)
        }
        session.addOutput(output)
        session.commitConfiguration()

        let session = self.session
        captureQueue.async {
            session.startRunning()
        }
    }

    /// 最新のフレームをそのまま返す (カメラ校正で明暗を読むため)。
    func copyLatestPixelBuffer() -> CVPixelBuffer? {
        latestBuffer.withLockUnchecked { $0 }
    }

    func advanceFrame() -> Bool {
        guard let pixelBuffer = latestBuffer.withLockUnchecked({ $0 }) else { return false }
        let id = ObjectIdentifier(pixelBuffer)
        if id == lastBufferID { return false }

        var cvTexture: CVMetalTexture?
        let status = CVMetalTextureCacheCreateTextureFromImage(
            kCFAllocatorDefault,
            textureCache,
            pixelBuffer,
            nil,
            .bgra8Unorm,
            CVPixelBufferGetWidth(pixelBuffer),
            CVPixelBufferGetHeight(pixelBuffer),
            0,
            &cvTexture
        )
        guard status == kCVReturnSuccess, let cvTexture, let texture = CVMetalTextureGetTexture(cvTexture) else { return false }
        lastCVTexture = cvTexture
        lastTexture = texture
        lastBufferID = id
        return true
    }

    func currentTexture() -> MTLTexture? {
        lastTexture
    }

    func setPaused(_ paused: Bool) {
        guard paused != isPaused else { return }
        isPaused = paused
        let session = self.session
        captureQueue.async {
            if paused { session.stopRunning() } else { session.startRunning() }
        }
    }

    func stop() {
        let session = self.session
        captureQueue.async {
            session.stopRunning()
        }
        latestBuffer.withLockUnchecked { $0 = nil }
        lastTexture = nil
        lastCVTexture = nil
    }
}

extension CameraSource: AVCaptureVideoDataOutputSampleBufferDelegate {
    nonisolated func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        latestBuffer.withLockUnchecked { $0 = buffer }
    }
}

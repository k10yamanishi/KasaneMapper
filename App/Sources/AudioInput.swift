import AVFoundation
import CoreMedia
import KasaneCore
import os

/// 直近のサンプル。取り込みスレッドが書き、メインスレッドが読む。チャンネルごとのリングバッファ。
private struct AudioHistory: Sendable {
    var channels: [[Float]] = []
    /// 次に書く位置 (どのチャンネルも同じ)。
    var writeIndex = 0
    /// 書くたびに増える。解析結果の作り直しの目安。
    var generation = 0

    mutating func append(_ newChannels: [[Float]]) {
        guard let frames = newChannels.first?.count, frames > 0 else { return }
        let length = ISFAudio.historyLength
        if channels.count != newChannels.count {
            channels = Array(repeating: [Float](repeating: 0, count: length), count: newChannels.count)
            writeIndex = 0
        }
        for (channel, samples) in newChannels.enumerated() {
            for (offset, sample) in samples.suffix(length).enumerated() {
                channels[channel][(writeIndex + offset) % length] = sample
            }
        }
        writeIndex = (writeIndex + min(frames, length)) % length
        generation &+= 1
    }

    /// チャンネルごとに古い順に並べたもの。
    var ordered: [[Float]] {
        channels.map { ring in Array(ring[writeIndex...] + ring[..<writeIndex]) }
    }
}

/// 音声の入力 (マイク、オーディオインターフェース、BlackHole など) を取り込み、シェーダー素材の音声の入力 (`audio` / `audioFFT`) に渡す値を作る。
///
/// 機器ごとに 1 つを `acquire` で共有し、使う素材がすべて `release` したら止める (メニューバーのマイクの印も消える)。
/// チャンネルは最大 2 (テクスチャの縦が 2 行)。マイクの使用はシステムに許可を求める (Info.plist の NSMicrophoneUsageDescription)。
@MainActor
final class AudioInput: NSObject {
    enum Status: Equatable {
        case starting
        case running
        /// マイクの使用が許可されていない
        case denied
        /// 機器が見つからない (外した、つながっていない)
        case unavailable
    }

    /// 機器の UID。nil はシステムの既定の入力。
    let deviceUID: String?
    private(set) var status: Status = .starting

    private static var shared: [String: (input: AudioInput, users: Int)] = [:]

    static func acquire(deviceUID: String?) -> AudioInput {
        let key = deviceUID ?? ""
        if let entry = shared[key] {
            shared[key] = (entry.input, entry.users + 1)
            return entry.input
        }
        let input = AudioInput(deviceUID: deviceUID)
        shared[key] = (input, 1)
        input.start()
        return input
    }

    static func release(_ input: AudioInput) {
        let key = input.deviceUID ?? ""
        guard let entry = shared[key], entry.input === input else { return }
        if entry.users > 1 {
            shared[key] = (input, entry.users - 1)
        } else {
            shared[key] = nil
            input.shutdown()
        }
    }

    private let session = AVCaptureSession()
    private let output = AVCaptureAudioDataOutput()
    private let captureQueue = DispatchQueue(label: "kasane.audio.capture")
    private let history = OSAllocatedUnfairLock(initialState: AudioHistory())
    private var isShutDown = false

    /// 同じフレームで複数の入力やシェーダーが読むので、取り込みが進むまで解析結果を使い回す。
    private var cachedGeneration = -1
    private var cachedSamples: [[Float]] = []
    private var cachedRows: [String: [[Float]]] = [:]

    private init(deviceUID: String?) {
        self.deviceUID = deviceUID
        super.init()
    }

    /// テクスチャの行 (チャンネルごと、`width` 個)。まだ何も届いていなければ無音を 1 行。
    func rows(for kind: ISFShader.Input.Kind, width: Int, gain: Float) -> [[Float]] {
        refreshSamples()
        let key = "\(kind.rawValue) \(width) \(gain)"
        if let rows = cachedRows[key] { return rows }
        let channels = cachedSamples.isEmpty ? [[]] : cachedSamples
        let rows = channels.map { samples in
            kind == .audioFFT ? ISFAudio.spectrum(samples, width: width, gain: gain) : ISFAudio.waveform(samples, width: width, gain: gain)
        }
        cachedRows[key] = rows
        return rows
    }

    /// いまの音量 (0...1、大きいチャンネル)。インスペクタのメーター用。
    func level(gain: Float) -> Float {
        refreshSamples()
        return cachedSamples.map { ISFAudio.level($0, gain: gain) }.max() ?? 0
    }

    private func refreshSamples() {
        let known = cachedGeneration
        let (generation, samples) = history.withLock { history in
            history.generation == known ? (history.generation, nil) : (history.generation, history.ordered)
        }
        guard let samples else { return }
        cachedGeneration = generation
        cachedSamples = samples
        cachedRows.removeAll()
    }

    private func start() {
        #if DEBUG
        if startDebugToneIfRequested() { return }
        #endif
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            configure()
        case .notDetermined:
            Task { @MainActor in
                let granted = await AVCaptureDevice.requestAccess(for: .audio)
                guard !self.isShutDown else { return }
                if granted { self.configure() } else { self.status = .denied }
            }
        default:
            status = .denied
        }
    }

    private func configure() {
        // UID を指定していてその機器が無ければ、既定の入力に替えずに「見つからない」とする
        let device = deviceUID.map { AVCaptureDevice(uniqueID: $0) } ?? AVCaptureDevice.default(for: .audio)
        guard let device, let input = try? AVCaptureDeviceInput(device: device) else {
            status = .unavailable
            return
        }
        session.beginConfiguration()
        // 32 ビット浮動小数、チャンネルごとに分かれた形で受け取る
        output.audioSettings = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsNonInterleaved: true,
        ]
        output.setSampleBufferDelegate(self, queue: captureQueue)
        guard session.canAddInput(input), session.canAddOutput(output) else {
            session.commitConfiguration()
            status = .unavailable
            return
        }
        session.addInput(input)
        session.addOutput(output)
        session.commitConfiguration()
        status = .running
        let session = self.session
        captureQueue.async {
            session.startRunning()
        }
    }

    private func shutdown() {
        isShutDown = true
        #if DEBUG
        debugTimer?.invalidate()
        debugTimer = nil
        #endif
        let session = self.session
        captureQueue.async {
            session.stopRunning()
        }
    }

    #if DEBUG
    /// 開発用: 起動引数 `-KasaneDebugAudio tone` で、マイクの代わりに合成した音を流す (自動操作で音に反応する絵を確かめるため。マイクの許可が要らない)。
    private var debugTimer: Timer?
    private var debugSampleIndex = 0

    private func startDebugToneIfRequested() -> Bool {
        guard UserDefaults.standard.string(forKey: "KasaneDebugAudio") == "tone" else { return false }
        status = .running
        debugTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.appendDebugTone() }
        }
        return true
    }

    /// 0.5 秒ごとのバスドラム (60 Hz の減衰)、ゆっくり揺れる和音、上下する高い音。左右で和音の強さを変える。
    private func appendDebugTone() {
        let rate: Float = 48000
        let frames = 800
        var left: [Float] = [], right: [Float] = []
        // 型を書いて式を分ける (長い式のままだと古いコンパイラーが型を決めきれない)
        let tau: Float = 2 * Float.pi
        for offset in 0..<frames {
            let t: Float = Float(debugSampleIndex + offset) / rate
            let beat: Float = t.truncatingRemainder(dividingBy: 0.5)
            let kick: Float = sin(tau * 60 * t) * exp(-beat * 12) * 0.6
            let notes: Float = sin(tau * 220 * t) + sin(tau * 277 * t) + sin(tau * 330 * t)
            let swell: Float = 0.6 + 0.4 * sin(tau * 0.25 * t)
            let chord: Float = notes * 0.08 * swell
            let pitch: Float = 2000 + 1500 * sin(tau * 0.1 * t)
            let sweep: Float = sin(tau * pitch * t) * 0.03
            left.append(kick + chord + sweep)
            right.append(kick + chord * 0.4 + sweep)
        }
        debugSampleIndex += frames
        let channels = [left, right]
        history.withLock { $0.append(channels) }
    }
    #endif
}

extension AudioInput: AVCaptureAudioDataOutputSampleBufferDelegate {
    nonisolated func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let format = CMSampleBufferGetFormatDescription(sampleBuffer),
              let description = CMAudioFormatDescriptionGetStreamBasicDescription(format)?.pointee,
              description.mFormatID == kAudioFormatLinearPCM,
              description.mFormatFlags & kAudioFormatFlagIsFloat != 0,
              description.mBitsPerChannel == 32
        else { return }

        var size = 0
        CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sampleBuffer, bufferListSizeNeededOut: &size, bufferListOut: nil, bufferListSize: 0,
            blockBufferAllocator: nil, blockBufferMemoryAllocator: nil, flags: 0, blockBufferOut: nil
        )
        guard size > 0 else { return }
        let raw = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { raw.deallocate() }
        let list = raw.bindMemory(to: AudioBufferList.self, capacity: 1)
        var blockBuffer: CMBlockBuffer?
        guard CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sampleBuffer, bufferListSizeNeededOut: nil, bufferListOut: list, bufferListSize: size,
            blockBufferAllocator: nil, blockBufferMemoryAllocator: nil,
            flags: kCMSampleBufferFlag_AudioBufferList_Assure16ByteAlignment, blockBufferOut: &blockBuffer
        ) == noErr else { return }

        // チャンネルごとに分かれていれば 1 バッファ 1 チャンネル、混ざっていれば 1 バッファに全チャンネル
        var received: [[Float]] = []
        for buffer in UnsafeMutableAudioBufferListPointer(list) {
            guard let data = buffer.mData else { continue }
            let stride = max(Int(buffer.mNumberChannels), 1)
            let frames = Int(buffer.mDataByteSize) / (MemoryLayout<Float>.size * stride)
            let samples = data.assumingMemoryBound(to: Float.self)
            for channel in 0..<stride where received.count < 2 {
                received.append((0..<frames).map { samples[$0 * stride + channel] })
            }
        }
        let channels = received
        history.withLock { $0.append(channels) }
    }
}

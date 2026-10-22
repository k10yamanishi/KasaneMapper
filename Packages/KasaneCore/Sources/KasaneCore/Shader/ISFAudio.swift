import Foundation

/// 音声の入力 (`audio` / `audioFFT`) に渡す値を作る。アプリはチャンネルごとの直近のサンプル (-1...1) を渡し、返った値を 1 行ずつテクスチャに書く。
///
/// - `audio`: 波形。各列が 1 サンプルで、無音が 0.5 (ISF の仕様)。`MAX` が無ければ直近 `waveformLength` 個。
/// - `audioFFT`: 直近 `fftSize` 個にハン窓をかけた FFT の振幅を、0 (`minimumDecibels` 以下) 〜 1 (`maximumDecibels` 以上) に並べ直したもの。
///   左が低い音。`MAX` が無ければ `spectrumLength` 個 (48 kHz で 1 列およそ 23 Hz)。
/// どちらも `gain` (dB) を掛けてから並べる (マイクの小さな音でも動くように)。
public enum ISFAudio {
    public static let waveformLength = 1024
    public static let fftSize = 2048
    public static let spectrumLength = fftSize / 2
    /// 取り込んでおくサンプル数 (波形にも FFT にも足りる数)。
    public static let historyLength = max(waveformLength, fftSize)
    /// FFT の値がこの強さで 0、`maximumDecibels` で 1 になる。
    public static let minimumDecibels: Float = -80
    public static let maximumDecibels: Float = -10

    /// テクスチャの横の個数。`MAX` があればそれ (1〜4096)。
    public static func width(of input: ISFShader.Input) -> Int {
        let native = input.kind == .audioFFT ? spectrumLength : waveformLength
        guard let maximum = input.maximum?.first, maximum.isFinite, maximum >= 1 else { return native }
        return min(Int(maximum), 4096)
    }

    /// 波形。直近 `waveformLength` 個を `width` 個に並べ直し、無音を 0.5 にする。サンプルが足りなければ前を無音で埋める。
    public static func waveform(_ samples: [Float], width: Int, gain: Float = 0) -> [Float] {
        let factor = amplitude(ofDecibels: gain)
        let recent = latest(samples, count: waveformLength).map { min(max(0.5 + 0.5 * $0 * factor, 0), 1) }
        return resampled(recent, to: width, takingPeaks: false)
    }

    /// 周波数ごとの強さ (0...1)。直近 `fftSize` 個の FFT を `width` 個に並べ直す (縮めるときは範囲の中の最大)。
    public static func spectrum(_ samples: [Float], width: Int, gain: Float = 0) -> [Float] {
        let input = latest(samples, count: fftSize)
        let (real, imaginary) = fft.transform(input)
        // ハン窓で振幅が半分になる分を戻し、片側の振幅にする (振幅 1 の正弦波が 1 = 0 dB)
        let scale = 4 / Float(fftSize) * amplitude(ofDecibels: gain)
        let range = maximumDecibels - minimumDecibels
        let values = (0..<spectrumLength).map { bin -> Float in
            let magnitude = (real[bin] * real[bin] + imaginary[bin] * imaginary[bin]).squareRoot() * scale
            let decibels = 20 * log10(max(magnitude, 1e-10))
            return min(max((decibels - minimumDecibels) / range, 0), 1)
        }
        return resampled(values, to: width, takingPeaks: true)
    }

    /// 音量のメーター用 (0...1)。直近 `waveformLength` 個の RMS を -60 dB 〜 0 dB で並べる。
    public static func level(_ samples: [Float], gain: Float = 0) -> Float {
        let recent = latest(samples, count: waveformLength)
        let mean = recent.reduce(0) { $0 + $1 * $1 } / Float(recent.count)
        let decibels = 20 * log10(max(mean.squareRoot() * amplitude(ofDecibels: gain), 1e-10))
        return min(max((decibels + 60) / 60, 0), 1)
    }

    private static func amplitude(ofDecibels decibels: Float) -> Float {
        pow(10, decibels / 20)
    }

    /// 末尾の `count` 個。足りなければ前を 0 で埋める。
    private static func latest(_ samples: [Float], count: Int) -> [Float] {
        if samples.count >= count { return Array(samples.suffix(count)) }
        return [Float](repeating: 0, count: count - samples.count) + samples
    }

    /// `width` 個に並べ直す。広げるときは線形補間、縮めるときは範囲の中の最大 (`takingPeaks`) か、等間隔に拾う。
    private static func resampled(_ values: [Float], to width: Int, takingPeaks: Bool) -> [Float] {
        let width = max(width, 1)
        let count = values.count
        guard width != count else { return values }
        if width < count, takingPeaks {
            return (0..<width).map { index in
                let lower = index * count / width
                let upper = max((index + 1) * count / width, lower + 1)
                return values[lower..<upper].max() ?? 0
            }
        }
        return (0..<width).map { index in
            let position = width == 1 ? 0 : Float(index) * Float(count - 1) / Float(width - 1)
            let lower = min(Int(position), count - 1)
            let upper = min(lower + 1, count - 1)
            let t = position - Float(lower)
            return values[lower] * (1 - t) + values[upper] * t
        }
    }

    private static let fft = RealFFT(size: fftSize)
}

/// 実数の入力にハン窓をかけて変換する、2 の累乗の大きさの FFT (基数 2、時間間引き)。
private struct RealFFT {
    let size: Int
    private let window: [Float]
    private let cosines: [Float]
    private let sines: [Float]
    private let bitReversed: [Int]

    init(size: Int) {
        self.size = size
        window = (0..<size).map { 0.5 - 0.5 * cos(2 * Float.pi * Float($0) / Float(size)) }
        cosines = (0..<size / 2).map { cos(2 * Float.pi * Float($0) / Float(size)) }
        sines = (0..<size / 2).map { sin(2 * Float.pi * Float($0) / Float(size)) }
        let bits = size.trailingZeroBitCount
        bitReversed = (0..<size).map { index in
            var reversed = 0
            for bit in 0..<bits where index & (1 << bit) != 0 {
                reversed |= 1 << (bits - 1 - bit)
            }
            return reversed
        }
    }

    /// `input` は `size` 個。実部と虚部を返す。
    func transform(_ input: [Float]) -> (real: [Float], imaginary: [Float]) {
        var real = [Float](repeating: 0, count: size)
        var imaginary = [Float](repeating: 0, count: size)
        real.withUnsafeMutableBufferPointer { re in
            imaginary.withUnsafeMutableBufferPointer { im in
                for index in 0..<size {
                    re[bitReversed[index]] = input[index] * window[index]
                }
                var length = 2
                while length <= size {
                    let half = length / 2
                    let step = size / length
                    var start = 0
                    while start < size {
                        for k in 0..<half {
                            let c = cosines[k * step], s = sines[k * step]
                            let a = start + k, b = a + half
                            // b 側に e^(-2πik/length) を掛ける
                            let tr = re[b] * c + im[b] * s
                            let ti = im[b] * c - re[b] * s
                            re[b] = re[a] - tr
                            im[b] = im[a] - ti
                            re[a] += tr
                            im[a] += ti
                        }
                        start += length
                    }
                    length *= 2
                }
            }
        }
        return (real, imaginary)
    }
}

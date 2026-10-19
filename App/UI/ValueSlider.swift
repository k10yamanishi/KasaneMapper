import SwiftUI

/// インスペクタ用のスライダー。
///
/// SwiftUI 側の再描画はドラッグ中に間引かれるので、モデルの値をそのまま Binding にするとツマミが古い位置へ戻って重く見える。
/// ここではドラッグ中の値を自前で持って即座に追従させ、モデルへは `onPreview` で流す。離したときに `onEditingChanged(false, 最後の値)` を 1 回だけ呼ぶ。
///
/// 数値をクリックすると直接入力でき (Return で確定、Esc でやめる)、ダブルクリックで既定値へ戻る。
struct ValueSlider: View {
    let title: LocalizedStringKey
    /// モデル側の現在値。ドラッグ中はこの値ではなく自前の値を表示する。
    let value: Double
    let range: ClosedRange<Double>
    /// 数値の表示。既定は小数 2 桁。表示に % が付く形式なら、入力した数は % として読む。
    var format: (Double) -> String = ValueSlider.decimalFormat
    /// ドラッグ中に毎回呼ばれる。モデルにはプレビューとして反映する。
    let onPreview: (Double) -> Void
    /// ドラッグ開始 (`true`) と終了 (`false`)。終了時にはそのときの値を渡すので、ここで Undo 付きの確定をする。
    let onEditingChanged: (Bool, Double) -> Void
    /// 数値のダブルクリックで既定値へ戻すとき。nil なら戻せない。
    var onReset: (() -> Void)? = nil
    /// 訳さずにそのまま出す見出し (シェーダーの入力名など)。あれば `title` より優先する。
    var verbatimTitle: String? = nil
    /// 値の刻み (1 なら整数で止まる)。nil なら連続。
    var step: Double? = nil

    @State private var draft: Double?
    @State private var isEditing = false
    @State private var isTyping = false
    @State private var typed = ""
    @FocusState private var fieldFocused: Bool

    static let decimalFormat: (Double) -> String = { $0.formatted(.number.precision(.fractionLength(2))) }
    static let integerFormat: (Double) -> String = { $0.formatted(.number.precision(.fractionLength(0))) }
    static let percentFormat: (Double) -> String = { $0.formatted(.percent.precision(.fractionLength(0))) }

    /// 範囲の広さに合わせた桁数の表示 (0〜0.05 なら 4 桁、0〜100 なら 1 桁)。刻みが 1 以上なら整数。
    static func adaptiveFormat(range: ClosedRange<Double>, step: Double?) -> (Double) -> String {
        if let step, step >= 1 { return integerFormat }
        let span = range.upperBound - range.lowerBound
        let digits = span <= 0.1 ? 4 : span <= 1 ? 3 : span < 100 ? 2 : 1
        return { $0.formatted(.number.precision(.fractionLength(digits))) }
    }

    private var shown: Double { draft ?? value }

    /// 刻みに合わせて丸め、範囲に収める。
    private func snapped(_ value: Double) -> Double {
        let rounded = step.map { step in step > 0 ? (value / step).rounded() * step : value } ?? value
        return min(max(rounded, range.lowerBound), range.upperBound)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                verbatimTitle.map { Text(verbatim: $0) } ?? Text(title)
                Spacer()
                if isTyping {
                    TextField("", text: $typed)
                        .textFieldStyle(.roundedBorder)
                        .multilineTextAlignment(.trailing)
                        .monospacedDigit()
                        .frame(width: 72)
                        .focused($fieldFocused)
                        .onSubmit { commitTyped() }
                        .onExitCommand { isTyping = false }
                        .onChange(of: fieldFocused) { _, focused in
                            // ほかをクリックして外れたときも確定する
                            if !focused, isTyping { commitTyped() }
                        }
                } else {
                    Text(format(shown))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .onTapGesture(count: 2) {
                            guard let onReset else { return }
                            draft = nil
                            onReset()
                        }
                        .onTapGesture { startTyping() }
                        .help("Click to type a value. Double-click to reset.")
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction { startTyping() }
                }
            }
            Slider(
                value: Binding(
                    get: { shown },
                    set: { newValue in
                        let value = snapped(newValue)
                        guard value != draft else { return }
                        draft = value
                        onPreview(value)
                    }
                ),
                in: range,
                onEditingChanged: { editing in
                    isEditing = editing
                    if editing {
                        onEditingChanged(true, shown)
                    } else {
                        // 離した位置の値をそのまま確定する。draft はモデルが追いついたとき (onChange) に捨てる
                        onEditingChanged(false, draft ?? value)
                        // モデルが値を受け付けなかった (変わらなかった) ときの保険。すぐに捨てると反映前の古い位置へ戻って見えるので、少し待つ
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                            if !isEditing { draft = nil }
                        }
                    }
                }
            )
        }
        .onChange(of: value) { _, _ in
            if !isEditing { draft = nil }
        }
    }

    private func startTyping() {
        typed = format(shown)
        isTyping = true
        fieldFocused = true
    }

    /// 入力した数を確定する。読めない数なら何もしない。範囲の外は端に寄せる。
    private func commitTyped() {
        isTyping = false
        var text = typed.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        let isPercent = format(shown).contains("%")
        text = text.replacingOccurrences(of: "%", with: "")
        guard var number = Double(text) else { return }
        if isPercent { number /= 100 }
        let value = snapped(number)
        draft = value
        onEditingChanged(true, shown)
        onPreview(value)
        onEditingChanged(false, value)
    }
}

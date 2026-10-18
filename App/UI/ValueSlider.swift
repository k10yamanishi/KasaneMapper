import SwiftUI

/// インスペクタ用のスライダー。
///
/// SwiftUI 側の再描画はドラッグ中に間引かれるので、モデルの値をそのまま Binding にするとツマミが古い位置へ戻って重く見える。
/// ここではドラッグ中の値を自前で持って即座に追従させ、モデルへは `onPreview` で流す。離したときに `onEditingChanged(false, 最後の値)` を 1 回だけ呼ぶ。
struct ValueSlider: View {
    let title: LocalizedStringKey
    /// モデル側の現在値。ドラッグ中はこの値ではなく自前の値を表示する。
    let value: Double
    let range: ClosedRange<Double>
    /// 数値の表示。既定は小数 2 桁。
    var format: (Double) -> String = ValueSlider.decimalFormat
    /// ドラッグ中に毎回呼ばれる。モデルにはプレビューとして反映する。
    let onPreview: (Double) -> Void
    /// ドラッグ開始 (`true`) と終了 (`false`)。終了時にはそのときの値を渡すので、ここで Undo 付きの確定をする。
    let onEditingChanged: (Bool, Double) -> Void
    /// 数値のダブルクリックで既定値へ戻すとき。nil なら戻せない。
    var onReset: (() -> Void)? = nil
    /// 訳さずにそのまま出す見出し (シェーダーの入力名など)。あれば `title` より優先する。
    var verbatimTitle: String? = nil

    @State private var draft: Double?
    @State private var isEditing = false

    static let decimalFormat: (Double) -> String = { $0.formatted(.number.precision(.fractionLength(2))) }
    static let integerFormat: (Double) -> String = { $0.formatted(.number.precision(.fractionLength(0))) }
    static let percentFormat: (Double) -> String = { $0.formatted(.percent.precision(.fractionLength(0))) }

    private var shown: Double { draft ?? value }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                verbatimTitle.map { Text(verbatim: $0) } ?? Text(title)
                Spacer()
                Text(format(shown))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .onTapGesture(count: 2) {
                        guard let onReset else { return }
                        draft = nil
                        onReset()
                    }
            }
            Slider(
                value: Binding(
                    get: { shown },
                    set: { newValue in
                        draft = newValue
                        onPreview(newValue)
                    }
                ),
                in: range,
                onEditingChanged: { editing in
                    isEditing = editing
                    if editing {
                        onEditingChanged(true, shown)
                    } else {
                        onEditingChanged(false, draft ?? value)
                        // モデルが追いついたら onChange で draft を捨てる。値が変わらなかった場合の保険として少し待ってから捨てる
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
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
}

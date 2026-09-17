# 引き継ぎメモ

最終更新: 2026-09-17

## いまの状態

- Phase 0〜2 の機能は実装済みで、`main` に push 済み (GitHub: https://github.com/k10yamanishi/KasaneMapper 、非公開)。
- Phase 2 の後半 (色補正 / ブレンド、エッジブレンド、カメラ、Syphon 出力、HAP) は、値を入れた書類を開いて表示を確認した。
  スライダーの手操作とカメラの許可ダイアログは、Mac の前で一度確かめてほしい。
- 次の候補は Phase 3: OSC / MIDI の制御、キューとシーン、DMX / LED、カメラを使った自動キャリブレーション (`docs/PLAN.md`)。

## どこから作業するか

| 場所 | できること | できないこと |
| --- | --- | --- |
| Mac (Xcode) を直接、または Claude デスクトップアプリの Remote Control で iPhone から | すべて (ビルド、実行、画面確認、コミット、push) | Mac がスリープすると止まる |
| claude.ai/code のクラウドセッション (GitHub のリポジトリを開く) | コードの編集、`Packages/KasaneCore` のテスト、コミット、push。push 後は GitHub Actions が macOS でビルドとテストを回す | アプリのビルドと実行、画面確認 |
| GitHub のモバイルアプリ | 差分の確認、小さな修正、Actions の結果の確認 | ビルド |

クラウドから進めるときの流れ: 編集 → `swift test --package-path Packages/KasaneCore` → コミット → push → Actions の結果を見る → 通っていれば次へ。
アプリの見た目に関わる変更は、あとで Mac で起動して確かめる。

## 最初にやること (新しい環境)

```bash
git clone --recursive git@github.com:k10yamanishi/KasaneMapper.git
cd KasaneMapper
scripts/bootstrap.sh   # Mac のみ。Xcode と XcodeGen (brew install xcodegen) が必要
open KasaneMapper.xcodeproj
```

Xcode 26 では Metal Toolchain が別部品なので、初回は `xcodebuild -downloadComponent MetalToolchain` が要る。

## 確認に使うもの

- `Fixtures/sample.kasane`: 1 面の書類。`Fixtures/test-loop.mp4` を相対パスで参照。
- `Fixtures/test-image.png`、`Fixtures/test-hap.mov`、`Fixtures/test-hapq.mov`: 静止画と HAP / HAP Q の動画。
- 素材 > Syphon > 「テストパターンを Syphon で配信」: 自分自身が Syphon サーバーになる。他アプリなしで Syphon 入力を試せる。

## 設計の要点

- 面は `Surface` (四隅かメッシュ、クロップ、マスク、色、ブレンド、出力の割り当て)。素材は `MediaSource` + 実行時の `TextureSource`。
- 描画は `QuadRenderer`。頂点バッファは `SurfaceGeometry` としてキャッシュ。マスクは `MaskRenderer` が GPU で塗る。
- 出力は「登録」と「表示中」を分ける (`OutputDisplay.isEnabled`)。表示中の出力はディスプレイの再接続で自動復帰。
- 書類は `KasaneDocument` (NSDocument)。読み書きは nonisolated 宣言なので `MainActor.assumeIsolated` で包む。

## 未解決・注意

- NDI SDK は未導入。NDI Tools の NDI Virtual Input 経由でカメラとして受ける。
- `External/Syphon-Framework` と `External/hap-in-avfoundation` はサブモジュール。フレームワークは `External/build/` に生成 (Git 管理外)。
- 出力ウィンドウを編集画面のあるディスプレイに開くと、編集ウィンドウは別のディスプレイへ自動で移る。1 台構成では確認が出る。

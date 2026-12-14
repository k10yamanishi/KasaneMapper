# 引き継ぎメモ

最終更新: 2026-12-14

## 別のセッション / 別の人が続けるとき (最短手順)

1. `git pull` して `main` の先頭にいることを確認する (ブランチは `main` だけ。作業はすべて `main` に直接コミットして push する運用)。
2. `CLAUDE.md` (Claude 用) か `AGENTS.md` (Codex 用。中身は同じ) を読む。約束ごとと落とし穴が書いてある。
3. `docs/PLAN.md` 9.5 の末尾「次の候補」から選ぶ。使い方の全体像は `docs/USAGE.md`、調査の根拠は `docs/UX-RESEARCH.md`。
4. Mac なら `scripts/bootstrap.sh` → Release でビルドして起動し、まず手で一通り触る (下の「確かめてほしいこと」)。
5. 区切りごとに日本語でコミットし `origin main` へ push。GitHub Actions が通ることを確認する。

未コミットの作業は無い。2026-12-14 は公開の準備 (ライセンス、著作権表示、DMG のスクリプト、コミットのアドレスの書き換え、README の更新) だけで、機能は足していない。
最後の実装は 2026-10-22 (ISF の音声の入力 `audio` / `audioFFT`、`IMPORTED` の画像、頂点シェーダー `.vs`、音に反応するプリセット 2 本)。
その前は 2026-10-20 (三角形と六角形の面を頂点で動かす)、2026-10-19 (プリセット映像 50 本と一覧、ロゴとアイコン)、2026-10-18 (回転 / 拡縮のつまみ、多角形・曲線の面、シーンのフェード、MIDI / OSC のラーン など)。

## いまの状態

- Phase 0〜2 と、`docs/UX-RESEARCH.md` の P0〜P2 (カメラ校正を除く) は実装済み。Phase 3 も DMX / LED とカメラ校正を除いて入った
  (OSC / MIDI / Web リモコン、MIDI / OSC のラーン、シーンとフェード、ISF シェーダー素材)。
  ISF は画像の入力、複数パス、音声の入力 (マイクなどに反応)、`IMPORTED`、頂点シェーダーまで読める (読めないのはキューブマップだけ)。プリセット映像は 52 本。
  すべて `main` に push 済み (GitHub: https://github.com/k10yamanishi/KasaneMapper )。
- 2026-10-20 に三角形と六角形の面を頂点で動かせるようにし、2026-10-22 に保存した書類で拡張子 .kasane が見えるようにした。
- 2026-12-14 に公開の準備をした。ライセンスを GPL v3 にし (`LICENSE`)、同梱ライブラリの著作権表示を `THIRD-PARTY-NOTICES.txt` にまとめて「Kasane Mapper について」と DMG に入れた。
  DMG は `scripts/make-dmg.sh` で作る (まだ ad-hoc 署名。Developer ID の署名と公証は `docs/PLAN.md` 8.5)。
  同じ日にコミットの作者のアドレスを GitHub の noreply に替え、過去のコミットも書き換えた。このためそれより前のコミットの ID はすべて変わっている
  (古い ID はコミットメッセージの中の "This reverts commit …" などに残っているが、今の履歴にはない)。
- ロゴとアプリアイコンは 2026-10-19 に作った (`Branding/`、`App/AppIcon.icon`、作り直しは `scripts/make-logo.swift`)。ワードマークと横組みのロゴも同じ日に足した (`Branding/kasane-logo*.svg`、書体は `Branding/Fonts/`)
- 何が入っているかの一覧と次の候補は `docs/PLAN.md` の 9.5、使い方は `docs/USAGE.md`、学生向けの手順は `docs/TUTORIAL.md` (GIF 付き)。
- カメラで四隅を合わせる機能 (グレイコードの構造化光) は一度入れたが、「最初は入れない」と決めて revert した (5327854 → 11e7569)。
  戻すときは 11e7569 を revert する。実機では一度も試していない。
- 2026-10-18 に自動で確かめたこと: 回転 / 拡縮のつまみのドラッグと Undo、曲線の面の点のドラッグ、シーンのフェード、OSC の住所とラーン、
  仮想 MIDI 機器からのノート / CC とラーン、Web リモコン (内蔵ブラウザを iPhone の幅にして) の面と角の選択とナッジ、ISF の例 3 本と保存 / 読み込み、テンプレート。
  このとき、MIDI を受けた瞬間にアプリが落ちる不具合 (以前からあった) と、面の選択を外すとウィンドウが縦に縮む不具合を見つけて直した。
- Mac の前で確かめてほしいこと (自動操作では試せていない):
  - 実物のマウス / トラックパッドでの回転・拡縮のつまみの手触り、インスペクタのスライダーとカラーピッカー
  - 実機の MIDI 機器、TouchOSC からのラーン、実際の iPhone / iPad の Safari での Web リモコン
  - ネットで配られている ISF シェーダーがどれくらい読めるか
  - 音に反応するシェーダー (素材 > プリセット映像 > 音のスペクトル / 音の波形) を本物のマイク、オーディオインターフェース、BlackHole で。マイクの許可ダイアログと、感度の効き方
    (自動の確認は Debug 版の合成音 `-KasaneDebugAudio tone` と、2026-10-22 に Debug 版で本物のマイクを少しだけ。音の大きさに対する動き方の好みは見ていない)
  - カメラの許可ダイアログ、2 台のプロジェクター

## 次の候補

`docs/PLAN.md` 9.5 の末尾と同じ。

1. DMX / Art-Net で LED テープや照明を出力の色に合わせる (Phase 3 の残り。機材が要る)
2. NDI SDK を入れて NDI を直接受ける (いまは NDI Virtual Input 経由)
3. 配布の準備 (Developer ID 署名と公証、Sparkle、README の更新、ライセンス。署名するときはカメラとマイクの entitlement を忘れない)
4. ネットで配られている ISF (VIDVOX の ISF-Files など) がどれくらい読めるかの確認と手当て
5. (保留) カメラ校正の実機検証

## どこから作業するか

| 場所 | できること | できないこと |
| --- | --- | --- |
| Mac (Xcode) を直接、または Claude デスクトップアプリの Remote Control で iPhone から | すべて (ビルド、実行、画面確認、コミット、push) | Mac がスリープすると止まる |
| claude.ai/code のクラウドセッション (GitHub のリポジトリを開く) | コードの編集、`Packages/KasaneCore` のテスト、コミット、push。push 後は GitHub Actions が macOS でビルドとテストを回す | アプリのビルドと実行、画面確認 |
| GitHub のモバイルアプリ | 差分の確認、小さな修正、Actions の結果の確認 | ビルド |

クラウドから進めるときの流れ: 編集 → `swift test --package-path Packages/KasaneCore` → コミット → push → Actions の結果を見る → 通っていれば次へ。
アプリの見た目に関わる変更は、あとで Mac で起動して確かめる。体感 (重さ) の確認は Release ビルドで行う (`docs/PLAN.md` 8.6)。

## 最初にやること (新しい環境)

```bash
git clone --recursive git@github.com:k10yamanishi/KasaneMapper.git
cd KasaneMapper
scripts/bootstrap.sh   # Mac のみ。Xcode と XcodeGen (brew install xcodegen) が必要
open KasaneMapper.xcodeproj
```

Xcode 26 では Metal Toolchain が別部品なので、初回は `xcodebuild -downloadComponent MetalToolchain` が要る。

## 確認に使うもの

- 自動で操作を確かめるとき: Debug ビルドを `open -n -g -a <Debug の .app> 書類 --args -ApplePersistenceIgnoreState YES -KasaneDebugScreen builtin` で起動し
  (ウィンドウを Mac 本体の画面に置き、前面に出さない)、`scripts/inject-events.swift "down x y; drag x y; up x y"` でマウス操作を送る。
  SwiftUI のボタンは注入したクリックだと 2 回目以降に効かないことがあるので、computer-use の app_click (アクセシビリティ) で押す。
  ユーザーは別の画面で作業していることが多いので、画面全体を乗っ取る操作は使わない。
  音に反応するシェーダーは、起動引数に `-KasaneDebugAudio tone` を足すとマイクの代わりに合成音で動く (Debug のみ。マイクの許可が要らない)。

- `Fixtures/ShaderSamples/`: 頂点シェーダー (`.vs`) と `IMPORTED` を使う ISF の見本 (プリセットではない)。
- `Fixtures/sample.kasane`: 2 面の書類。素材は `Fixtures/test-loop.mp4` (相対パス)、テストパターン、生成素材のストライプ。
- `Fixtures/test-image.png`、`Fixtures/test-hap.mov`、`Fixtures/test-hapq.mov`: 静止画と HAP / HAP Q の動画。
- 素材 > Syphon > 「テストパターンを Syphon で配信」: 自分自身が Syphon サーバーになる。他アプリなしで Syphon 入力を試せる。
- リモート操作は Output メニューでオンにする: OSC は UDP 9000、Web リモコンは `http://<Mac の IP>:9001/`、MIDI はつながっている全機器から受ける。

## 設計の要点

- 面は `Surface` (四隅 / 辺を曲げる / メッシュ、図形の切り抜き、クロップ、マスク、色、ブレンド、縁のフェード、出力の割り当て、ロック)。素材は `MediaSource` + 実行時の `TextureSource` (`App/Sources/`。内蔵の生成素材は `GeneratorSource`)。
- 状態の変更は `MappingState` 経由で、編集は Undo に載せる。選択は `selectedSurfaceIDs` (複数選択)。シーン (`Scene`) は面の表示 / 不透明度 / 形を保存する。
- 描画は `QuadRenderer`。頂点バッファは `SurfaceGeometry` としてキャッシュ。マスクは `MaskRenderer` が GPU で塗る。
- ビューは常時描画しない。`FrameClock` が素材の `hasNewFrame` を見て、新しいフレームがあるときだけ再描画を頼む (`docs/PLAN.md` 8.6)。
- 出力は「登録」と「表示中」を分ける (`OutputDisplay.isEnabled`)。表示中の出力はディスプレイの再接続で自動復帰。出力ペインのタブは書類に追加した出力ごと。
- リモート操作は `App/Remote/`。`OSCServer` / `MIDIReceiver` / `WebRemoteServer` が受け、`RemoteCommands` が最前面の書類に適用する。設定は `RemoteHub` が持つ。
- 書類は `KasaneDocument` (NSDocument)。読み書きは nonisolated 宣言なので `MainActor.assumeIsolated` で包む。書類はタブにまとめない (`tabbingMode = .disallowed`、タブの見た目は出力の切り替えに使っている)。

## 未解決・注意

- NDI SDK は未導入。NDI Tools の NDI Virtual Input 経由でカメラとして受ける。
- `External/Syphon-Framework` と `External/hap-in-avfoundation` はサブモジュール。フレームワークは `External/build/` に生成 (Git 管理外)。
  Finder で開くとサブモジュールの中に `.DS_Store` ができ、`git status` に `? External/Syphon-Framework` と出るが害はない。
- 出力ウィンドウを編集画面のあるディスプレイに開くと、編集ウィンドウは別のディスプレイへ自動で移る。1 台構成では確認が出る。
- 署名は ad-hoc で Hardened Runtime を切っている。配布するときは `docs/PLAN.md` 8.5 の手順で戻す。

# Kasane Mapper — Claude 向けの作業メモ

macOS 向けプロジェクションマッピングソフト (Swift 6 + Metal + AppKit / SwiftUI)。
方針と進捗は `docs/PLAN.md`、使い方は `docs/USAGE.md`、学生向けの手順は `docs/TUTORIAL.md`、引き継ぎの要点は `docs/HANDOVER.md`。

## 環境ごとにできること

- **この Mac (Xcode あり)**: `xcodegen generate` → `xcodebuild -project KasaneMapper.xcodeproj -scheme KasaneMapper -configuration Debug build` でビルド。アプリの起動と画面確認もここで。
- **Linux のクラウドセッション**: アプリはビルドできない。`Packages/KasaneCore` は Apple 専用モジュールに依存していないので `swift test --package-path Packages/KasaneCore` でコアのテストは通る。
  アプリ側の変更は push して GitHub Actions (`.github/workflows/ci.yml`、macOS ランナー) の結果で確認する。

## コマンド

```bash
scripts/bootstrap.sh          # クローン直後: サブモジュール取得 + Syphon / HAP のビルド + Xcode プロジェクト生成
scripts/test-core.sh          # KasaneCore のテスト (中間物をリポジトリ外に置く)
scripts/make-dmg.sh           # 配布用の DMG を build/ に作る (Release でビルド、LICENSE と THIRD-PARTY-NOTICES.txt を同梱)
scripts/make-logo.swift       # ロゴとアプリアイコンを作り直す (Branding/ と App/AppIcon.icon。形と色はこのスクリプトにだけ書く)
xcodegen generate             # project.yml を変えたら / ファイルを追加したら
```

`xcodebuild` に `-derivedDataPath` を渡さない (Xcode 標準の DerivedData を使う)。

## 約束ごと

- コミットメッセージは日本語。区切りごとにコミットし、`origin main` へ push する。
- リポジトリは公開される前提で書く (ライセンスは GPL v3)。秘密情報や個人のメールアドレスをコミットに入れない。コミットの作者のアドレスは GitHub の noreply (このリポジトリの `.git/config` で設定済み)。
  外部のライブラリを足したら、`THIRD-PARTY-NOTICES.txt` にそのライセンスの条文を足す。
- UI の文字列は英語をキーにして `App/Localizable.xcstrings` に日本語訳を必ず足す。AppKit 側は `L("...")`、SwiftUI は文字列リテラルで自動。
- 保存形式 (`MappingProject`) に項目を足すときは `decodeIfPresent` で既定値を補い、古い書類が開けるようにする。テストも足す。
- 状態の変更は `MappingState` 経由。編集操作は Undo に載せる (`updateSurface(_:undoingFrom:actionName:)` など)。
- 新しい機能は `docs/USAGE.md` (使い方) と `docs/PLAN.md` (実装メモと次の項目) を更新する。

## 構成

- `App/` アプリ本体。`Canvas/` (Metal 描画、入力 / 出力ペイン)、`Sources/` (素材)、`Output/` (出力ウィンドウ)、`Document/` (NSDocument)、`UI/` (SwiftUI)
- `Packages/KasaneCore` データモデルと数学 (純粋 Swift、テスト付き)
- `External/` サブモジュール (Syphon、HapInAVFoundation) と生成物 `External/build/` (Git 管理外)
- `Fixtures/` 手動テスト用の動画 / 画像 / サンプル書類
- `Branding/` ロゴの原稿 (SVG / PNG)。アプリアイコンは `App/AppIcon.icon` (Icon Composer の書類)。どちらも `scripts/make-logo.swift` が作るので手で直さない

## 落とし穴

- `~/Documents` は iCloud 同期なので、プロジェクトは `~/Developer` に置いてある。
- AppleScript の `quit` は未保存の書類を黙って保存するので使わない。終了は ⌘Q か `pkill -x "Kasane Mapper"`。
- SwiftUI のスライダーやドラッグ並べ替えは合成入力では動かない。自動操作で確認するときはメニュー経由か、値を書いた書類を開く。
- 出力ペインのドラッグ (四隅、回転 / 拡縮のつまみ、マスクの点) を自動で確かめるときは、Debug ビルドに入っている `App/Debug/DebugEventInjector.swift` へ `scripts/inject-events.swift "down x y; drag x y; up x y"` で操作を送る (座標はウィンドウ左上原点のポイント)。アプリを前面に出さずに済む。外から CGEvent を送っても背面のアプリには届かない。
  背面のアプリではメニューの操作が書類に届かないので、メニューは `menu 素材/未使用の素材をすべて外す` のように名前で押す (キーの `key` も、このウィンドウの応答チェーンでメニューを探して送る)。
  パネルなど書類以外のウィンドウへは `target 題名の一部` で送り先を変えられるが、パネルへの注入クリックはアプリを前面に出してしまうので、ユーザーが作業中なら使わない。
  SwiftUI のボタンは注入したクリックだと 2 回目以降に効かないことがあるので、computer-use の app_click (アクセシビリティ) で押す。
  ユーザーが別の画面で作業しているときは `open -n -g -a <Debug の .app> 書類 --args -ApplePersistenceIgnoreState YES -KasaneDebugScreen builtin` で起動する (ウィンドウを Mac 本体の画面に置き、前面に出さない)。画面全体を乗っ取る操作は使わない。
  音に反応するシェーダー (ISF の `audio` / `audioFFT`) を確かめるときは、起動引数に `-KasaneDebugAudio tone` を足すとマイクの代わりに合成音が流れる (Debug のみ。マイクの許可が要らない)。
- `MTKView` を常時描画 (`isPaused = false`) にしない。drawable 待ちでメインスレッドが止まって操作が重くなる。ライブ素材の再描画は `MappingState` の `FrameClock` が `hasNewFrame` を見て頼む (`docs/PLAN.md` 8.6)。
- 右のインスペクタは `NSSplitViewItem(sidebarWithViewController:)` で置いている (macOS 26 で左のサイドバーと同じ角丸のカードにするため)。標準の `toggleInspector:` は inspector 扱いの項目を探して無効になるので、パネルの開閉は `MainWindowController.toggleSidebarPanel / toggleInspectorPanel` と自前のツールバー項目で行う。
- 書類ウィンドウは `.fullSizeContentView` (中身がツールバーの下まで伸びる)。ペインの見出しなどは safe area から並べる。
  外すと、macOS 27 がツールバーの背景を中身の上端 (ツールバーの 1 段下) に置き、出力ペインの見出しとインスペクタの先頭を隠す。
  レイアウトを疑うときは Debug 版で `scripts/inject-events.swift "dump /tmp/views.txt"` を送ると、ビューの位置と safe area が書き出される。
- サイドバーとインスペクタの `NSHostingController.sizingOptions` は `[]` (SwiftUI の大きさをウィンドウに伝えない)。既定のままだと面の選択を外したときにウィンドウが縦に縮み、
  `[.minSize]` だとドラッグ中の描き直しで最小幅の見積もりが変わってウィンドウの幅が変わる。そのかわり、インスペクタの行は欄の既定の幅 250pt に収まる形にする
  (収まらないとフォームが欄の外へはみ出し、カードが端に張り付いてスクロールバーが切れる。セグメント表示や横一列のボタンは要注意)。
  確かめるときは Debug 版で `dump` し、`PlatformContainer` の幅がインスペクタの欄と同じか見る。
- 書類は macOS 標準のタブにまとめない (`MainWindowController` の `tabbingMode = .disallowed`)。出力ペインの見出しのタブ (出力の切り替え) と紛らわしいため。
- 体感の確認は Release ビルドで。`open -n` に書類を渡すと Launch Services が Debug 版を起動することがあるので、`open -n -a <Release の .app> 書類` の形で開き、`pgrep -x "Kasane Mapper"` で 1 つだけか確かめる。
- アイコンを変えたのに Dock や Finder が前の絵 (アイコンの無いアプリの方眼の絵など) のままなら、`.app` のフォルダの日時が古いせい。Xcode はビルドし直しても `.app` 自体の日時を変えないので、
  macOS が変化に気づかない。`touch <.app>` と `/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f <.app>` のあとでアプリを起動し直す。

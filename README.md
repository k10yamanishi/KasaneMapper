<h1>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="Branding/kasane-logo-dark.svg">
    <img src="Branding/kasane-logo.svg" width="360" alt="Kasane Mapper">
  </picture>
</h1>

macOS 向けプロジェクションマッピングソフト。MadMapper 相当の機能を Swift + Metal でネイティブに実装する。

制作方針と計画は [docs/PLAN.md](docs/PLAN.md)、使い方は [docs/USAGE.md](docs/USAGE.md)、初めての人向けの手順は [docs/TUTORIAL.md](docs/TUTORIAL.md) を参照。

## 必要環境

- macOS 14 以降 / Apple Silicon
- Xcode 26 以降 + Metal Toolchain (`xcodebuild -downloadComponent MetalToolchain`)
- XcodeGen (`brew install xcodegen`)

## セットアップ

```bash
scripts/bootstrap.sh
open KasaneMapper.xcodeproj
```

`bootstrap.sh` はサブモジュール (Syphon、HapInAVFoundation) の取得、両フレームワークのビルド、Xcode プロジェクトの生成をまとめて行う。
`.xcodeproj` と `External/build/` は Git 管理しない。`project.yml` を編集したら `xcodegen generate` を再実行する。
Syphon や HAP のサブモジュールを更新したら `scripts/build-syphon.sh` / `scripts/build-hap.sh` を実行する。

## 使い方

画面は左からサイドバー (サーフェスと素材の一覧)、INPUT (素材とクロップ)、OUTPUT (出力先の四隅)、インスペクタ (名前、表示、不透明度、素材、反転) の 3 列。ツールバーのボタンか View メニュー (⌃⌘S / ⌃⌘I) でサイドバーとインスペクタを畳める。

- プロジェクトは `.kasane` (JSON) として **File > Save** (⌘S) で保存し、**File > Open…** (⌘O) や Finder のダブルクリックで開く。動画は書類からの相対パスで記録されるので、書類と同じフォルダ以下に置くとフォルダごと移動できる。
- Quad の移動と上下反転は **Edit > Undo / Redo** (⌘Z / ⌘⇧Z) で戻せる。未保存の変更があるとウィンドウを閉じるときに確認が出る。
- **File > Import Media…** (⌘I)、キャンバスへのドラッグ＆ドロップ、Finder の「このアプリケーションで開く」のいずれかで動画や静止画を読み込む。動画はループ再生。音声は既定でミュートで、インスペクタの Audio でミュート解除、音量、出力デバイスを素材ごとに設定できる。
- **Source > Syphon** に他アプリの Syphon サーバーが並ぶ。選ぶとその映像を貼る。「Publish Test Pattern Server」で自分がテスト用サーバーになり、他アプリや自分自身から受信を試せる。
- Space で全ての動画を再生 / 一時停止。⌘⇧F で選択中のサーフェスを上下反転 (OpenGL 製 Syphon サーバーが逆さまに届くとき用)。
- **Surface > Add Surface** (⌘⇧N) でサーフェスを増やす。キャンバスでは面の内側やハンドルをクリックすると選択が切り替わる。Delete で削除、⌘] / ⌘[ で重ね順を前後に。サイドバーではドラッグで並べ替え、ダブルクリックで名前を変更できる。
- サイドバーの素材をサーフェスの行にドラッグすると割り当てられる。使われていない素材は右クリックの「Remove from Library」で外せる。
- OUTPUT で選択中のサーフェスの 4 隅をドラッグして透視ワープ。矢印キーで 1px、Shift 付きで 10px の微調整。⌘R でリセット。
- INPUT では素材のどの範囲を使うか (クロップ) を 4 隅で指定する。⌘⇧R でリセット。
- 動画や Syphon は素材ライブラリに追加され、選択中のサーフェスに割り当てられる。Source > Test Pattern (⌘T) でそのサーフェスをテストパターンに戻す。
- **Output** メニューで出力先ディスプレイを選ぶと、そのディスプレイ全面に出力する (⌘⌥1〜9 でも切替)。選んだディスプレイは書類に保存され、開き直したときや再接続時に自動で復帰する。
- サーフェスはインスペクタの Output で特定の出力に割り当てられる (既定は全出力)。OUTPUT ペイン右上のポップアップで編集する出力を切り替えると、その出力の実寸比の枠に載っているサーフェスだけが表示される。
- Esc または ⌘⇧W で全ての出力を閉じる。

## コアロジックのテスト

```bash
scripts/test-core.sh
```

Xcode 上では KasaneMapper スキームの Test でも同じテストが走る。

## 置き場所についての注意

プロジェクトは `~/Developer/KasaneMapper` に置く。書類フォルダやデスクトップは iCloud Drive の
同期対象で、Git の管理ファイルやビルド中間物まで同期されるうえ、同期側が付ける Finder 属性で
codesign が失敗することがある。同期フォルダには戻さない。

- `xcodebuild` に `-derivedDataPath` を渡さず、Xcode 標準の `~/Library/Developer/Xcode/DerivedData` を使う。
- SwiftPM のテストは `scripts/test-core.sh` 経由で実行する (中間物を `~/Library/Caches` に置き、リポジトリを汚さない)。

## 構成

```
KasaneMapper/
├── App/                    アプリ本体 (AppKit + Metal)
│   ├── main.swift
│   ├── AppDelegate.swift   メニューと起動処理
│   ├── AppServices.swift   Metal デバイスとレンダラーの共有
│   ├── MainWindowController.swift
│   ├── MappingState.swift  書類の編集状態 (Undo 対応)
│   ├── Document/           NSDocument (.kasane の読み書き)
│   ├── Canvas/             INPUT / OUTPUT のキャンバスとレンダラー、Metal シェーダー
│   ├── UI/                 サイドバーとインスペクタ (SwiftUI)、ペインの見出し
│   ├── Sources/            素材 (テストパターン、静止画、動画、Syphon)
│   └── Output/             出力ウィンドウとディスプレイ管理
├── External/Syphon-Framework/  Syphon のサブモジュール (BSD ライセンス)
├── Fixtures/               手動テスト用の動画
├── Packages/KasaneCore/    データモデルと数学 (純粋 Swift、テスト付き)
├── docs/PLAN.md            制作方針
├── scripts/                補助スクリプト
└── project.yml             XcodeGen のプロジェクト定義
```

## ライセンス

Kasane Mapper は [GNU General Public License v3.0](LICENSE) で配布する。

組み込んでいる外部のライブラリは、それぞれのライセンスに従う。

- [Syphon](https://github.com/Syphon/Syphon-Framework): BSD ライセンス (`External/Syphon-Framework/License.txt`)
- [HapInAVFoundation](https://github.com/Vidvox/hap-in-avfoundation): BSD ライセンス (`External/hap-in-avfoundation/LICENSE`)

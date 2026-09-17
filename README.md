# Kasane Mapper

macOS 向けプロジェクションマッピングソフト。MadMapper 相当の機能を Swift + Metal でネイティブに実装する。

制作方針と計画は [docs/PLAN.md](docs/PLAN.md) を参照。

## 必要環境

- macOS 14 以降 / Apple Silicon
- Xcode 26 以降 + Metal Toolchain (`xcodebuild -downloadComponent MetalToolchain`)
- XcodeGen (`brew install xcodegen`)

## セットアップ

```bash
xcodegen generate
open KasaneMapper.xcodeproj
```

`.xcodeproj` は Git 管理しない。`project.yml` を編集したら `xcodegen generate` を再実行する。

## 使い方 (Phase 0)

- **File > Open Video…** (⌘O)、キャンバスへのドラッグ＆ドロップ、Finder の「このアプリケーションで開く」のいずれかで動画を読み込む。ループ再生、音声はミュート。
- **Source > Test Pattern** (⌘T) で位置合わせ用パターンに戻す。Space で再生 / 一時停止。
- キャンバスの 4 隅をドラッグして透視ワープ。矢印キーで 1px、Shift 付きで 10px の微調整。Cmd+R でリセット。
- **Output** メニューで出力先ディスプレイを選ぶと、そのディスプレイ全面に出力する (⌘⌥1〜9 でも切替)。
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
│   ├── AppDelegate.swift
│   ├── MainWindowController.swift
│   ├── MappingState.swift  エディタと出力が共有する状態
│   ├── Canvas/             マッピングキャンバスとレンダラー、Metal シェーダー
│   ├── Sources/            素材 (テストパターン、動画)
│   └── Output/             出力ウィンドウとディスプレイ管理
├── Fixtures/               手動テスト用の動画
├── Packages/KasaneCore/    データモデルと数学 (純粋 Swift、テスト付き)
├── docs/PLAN.md            制作方針
├── scripts/                補助スクリプト
└── project.yml             XcodeGen のプロジェクト定義
```

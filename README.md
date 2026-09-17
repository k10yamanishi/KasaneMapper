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
│   └── Canvas/             マッピングキャンバスとレンダラー、Metal シェーダー
├── Packages/KasaneCore/    データモデルと数学 (純粋 Swift、テスト付き)
├── docs/PLAN.md            制作方針
├── scripts/                補助スクリプト
└── project.yml             XcodeGen のプロジェクト定義
```

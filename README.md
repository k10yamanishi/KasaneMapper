<h1>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="Branding/kasane-logo-dark.svg">
    <img src="Branding/kasane-logo.svg" width="360" alt="Kasane Mapper">
  </picture>
</h1>

macOS 向けのプロジェクションマッピングソフト。Swift と Metal で書いたネイティブアプリで、プロジェクターで壁や物体に映像を貼り付ける。

- 初めての人は [docs/TUTORIAL.md](docs/TUTORIAL.md) (白い箱に映してシーンを切り替えるまで、GIF 付き)
- 操作の一覧は [docs/USAGE.md](docs/USAGE.md) (アプリのヘルプ > Kasane Mapper の使い方 (⌘?) でも同じものが開く)
- 制作方針と実装メモは [docs/PLAN.md](docs/PLAN.md)

## ダウンロード

[Releases](https://github.com/k10yamanishi/KasaneMapper/releases) から DMG を落として、アプリを Applications フォルダにドラッグする。Apple Silicon の Mac、macOS 14 以降。
まだ Apple の公証を受けていないので、最初に開くときはシステム設定 > プライバシーとセキュリティの「このまま開く」を押す。

## 必要環境 (ビルドする場合)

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

## できること

- **面 (サーフェス)**: 四角の四隅を動かす透視ワープ、三角 / 六角形の頂点、多角形 / 曲線の輪郭、辺を曲げる (柱やアーチ)、メッシュワープ (曲面)。回転・拡大縮小、吸着、複数選択、ロック、数値入力。
- **素材**: 動画 (HAP を含む)、静止画、カメラ、Syphon、ISF のシェーダー (音に反応するものを含む)。プリセット映像 52 本を一覧から選べる。
- **見た目の調整**: 不透明度、色とブレンド、縁のフェード、面ごとのマスク、出力全体のマスク、参考画像 (現場の写真を下敷きにする)。
- **出力**: ディスプレイごとの全画面出力、プロジェクターを横に並べる一括設定、エッジブレンド、マスターフェーダー、Syphon での送出。
- **本番の操作**: シーンの保存と呼び出し、OSC / MIDI (ラーンで割り当て)、iPhone / iPad のブラウザから操作する Web リモコン。
- **書類**: `.kasane` (JSON) で保存し、素材は書類からの相対パスで記録する。テンプレートから新規、素材を書類のフォルダに集める、取り消し / やり直し。
- 日本語と英語の表示 (macOS の言語設定に従う)。

## 配布用の DMG を作る

```bash
scripts/make-dmg.sh
```

Release でビルドし、アプリと `/Applications` へのリンク、`LICENSE.txt`、`THIRD-PARTY-NOTICES.txt` を並べた DMG を `build/` に作る。
今は ad-hoc 署名なので、受け取った人はシステム設定 > プライバシーとセキュリティの「このまま開く」で開く。Developer ID の署名と公証は [docs/PLAN.md](docs/PLAN.md) の 8.5。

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
├── App/                    アプリ本体 (AppKit + SwiftUI + Metal)
│   ├── AppDelegate.swift   メニューと起動処理
│   ├── MappingState.swift  書類の編集状態 (Undo 対応)
│   ├── Canvas/             入力 / 出力のキャンバスとレンダラー、Metal シェーダー
│   ├── Document/           NSDocument (.kasane の読み書き)
│   ├── Output/             出力ウィンドウ、ディスプレイ管理、Syphon の送出
│   ├── Remote/             OSC / MIDI / Web リモコン
│   ├── Sources/            素材 (動画、HAP、静止画、カメラ、Syphon、シェーダー、音声の入力)
│   ├── UI/                 サイドバー、インスペクタ、ヘルプ、プリセットの一覧 (SwiftUI)
│   ├── Debug/              Debug ビルドだけの自動操作の受け口
│   ├── Localizable.xcstrings  UI の日本語訳
│   └── AppIcon.icon        アプリアイコン (scripts/make-logo.swift が作る)
├── Packages/KasaneCore/    データモデル、数学、ISF の変換 (純粋 Swift、テスト付き)
├── External/               Syphon と HapInAVFoundation のサブモジュール (ビルド結果は External/build、Git 管理外)
├── Fixtures/               手動テスト用の動画・画像・書類と、プリセットのシェーダー
├── Branding/               ロゴの原稿 (scripts/make-logo.swift が作る)
├── docs/                   使い方、チュートリアル、制作方針、引き継ぎのメモ
├── scripts/                セットアップ、テスト、DMG、ロゴなどの補助スクリプト
└── project.yml             XcodeGen のプロジェクト定義
```

## ライセンス

Kasane Mapper は [GNU General Public License v3.0](LICENSE) で配布する。

組み込んでいる外部のライブラリは、それぞれのライセンスに従う。

- [Syphon](https://github.com/Syphon/Syphon-Framework): BSD ライセンス (`External/Syphon-Framework/License.txt`)
- [HapInAVFoundation](https://github.com/Vidvox/hap-in-avfoundation): BSD ライセンス (`External/hap-in-avfoundation/LICENSE`)

ロゴの文字を作るための書体 (`Branding/Fonts/` の Zen Kaku Gothic New、しっぽり明朝 B1。使う字だけに絞ったもの) は SIL Open Font License 1.1 (`Branding/Fonts/*-OFL.txt`)。アプリには入っていない。

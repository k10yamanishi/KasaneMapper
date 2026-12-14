# Kasane Mapper 制作方針

最終更新: 2026-10-19

## 1. 概要と決定事項

- **プロダクト**: macOS 向けプロジェクションマッピングソフト。MadMapper 相当の機能を段階的に実装する。
- **名前**: Kasane Mapper（重ね）。サーフェスやメディアを「重ねる」操作と、襲の色目（重ね色）に由来。
  - フォルダ名 / Xcode プロジェクト名 / スキーム名: `KasaneMapper`
  - 表示名: `Kasane Mapper`
  - バンドル ID の仮置き: `com.kasanemapper.app`（正式なドメインが決まったら変更）
  - ロゴ / アプリアイコン: 点線の立方体（投影先）に、最後の一面を四隅のつまみで合わせている途中の絵。地は和紙 `#F3EDE2`、面は藍 `#2B3A67`・紅 `#D7003A`・橙 `#F08300`。ダークモードは地が夜の紺 `#14213D` で、上の面が生成りになる。原稿は `Branding/`
  - ワードマーク: 「Kasane Mapper」を Zen Kaku Gothic New Bold、その下の「かさね」をしっぽり明朝 B1 Bold (紅) で組む (どちらも OFL)。マークの右に置いた横組みのロゴも `Branding/` にある
- **対象環境**: Apple Silicon Mac、macOS 14 以降。Intel は非対応。
- **配布形態**: Mac App Store ではなく Developer ID + 公証の DMG 配布。Syphon や全画面制御がサンドボックスと相性が悪いため。
- **開発言語 / 描画**: Swift 6 + Metal。キャンバスは AppKit、パネル類は SwiftUI。

## 2. ゴールとスコープ

最初のゴールは「自分の現場で使える MVP」。MadMapper の全機能を最初から追わず、以下の順で積み上げる。

| フェーズ | 内容 | 完了条件 |
| --- | --- | --- |
| Phase 0 PoC | Quad の 4 隅ドラッグワープ、外部ディスプレイ全画面、動画と Syphon のテクスチャ化 | 実プロジェクターで四角を合わせられる |
| Phase 1 MVP | 画像 / 動画 / Syphon / テストパターン入力、Quad サーフェス、複数ディスプレイ出力、保存と読込、Undo、Input / Output 2 ペイン UI、矢印キー微調整 | 1 案件を Kasane Mapper だけで回せる |
| Phase 2 | グリッド / ベジェのメッシュワープ、ポリゴンマスク、色補正とブレンドモード、エッジブレンド、NDI、カメラ、HAP、Syphon 出力 | 複数プロジェクターの現場に耐える |
| Phase 3 | ISF / シェーダー素材、OSC / MIDI ラーン、キューとシーンのフェード、DMX / LED マッピング、カメラを使った自動キャリブレーション | MadMapper の主要機能をカバー |

## 3. 技術選定

### 言語・フレームワーク

- **Swift 6 + Metal** をネイティブで使う。
- マッピングキャンバスは `MTKView`（AppKit の `NSView`）。マウス操作の精度と高頻度の再描画が必要なため。
- インスペクタやメディアライブラリなどのパネルは SwiftUI。`NSHostingView` で AppKit に埋め込む。
- 代替案として openFrameworks を検討したが、macOS では OpenGL が非推奨で UI の作り込みも難しいため見送り。

### 要素技術

| 用途 | 採用技術 | 備考 |
| --- | --- | --- |
| 動画再生 | AVFoundation + `CVMetalTextureCache` | ハードウェアデコード、ゼロコピーでテクスチャ化 |
| HAP コーデック | HapInAVFoundation (Vidvox, BSD) | Phase 2。業界標準なので必須 |
| Syphon 入出力 | Syphon Framework (BSD) | Metal 対応済み。SwiftPM 非対応のためサブモジュール + `scripts/build-syphon.sh` で framework を生成して埋め込む |
| NDI | NDI SDK (C API) | EULA とロゴ表記要件を確認 |
| カメラ | AVCaptureSession | Phase 2 |
| OSC | Network.framework で自前実装、または OSCKit | Phase 3 |
| MIDI | CoreMIDI | Phase 3 |
| DMX / Art-Net | UDP 自前実装 | Phase 3 |
| ジェネレーティブ素材 | 独自 Metal シェーダー。ISF は SPIRV-Cross で MSL へ変換 | Phase 3 |
| 自動更新 | Sparkle (MIT) | 配布時 |
| プロジェクト保存 | `Codable` → JSON、メディアは相対パス参照 | |
| Undo | `NSUndoManager` | |
| Xcode プロジェクト生成 | XcodeGen (`project.yml`) | `.xcodeproj` は Git 管理しない |

## 4. アーキテクチャ

パイプラインは Source → Surface → Output の 3 層。

```
Sources  (毎フレーム MTLTexture を供給: 画像 / 動画 / Syphon / NDI / カメラ / テストパターン)
   │
Surfaces (形状 + ワープ + 入力クロップ + マスク + 色補正 + 不透明度 + 重ね順。Source と Output を ID で参照)
   │
Outputs  (ディスプレイ 1 台につき NSWindow 1 枚 + CAMetalLayer。属する Surface を z 順で描く)
```

- **Source**: `TextureSource` プロトコルで抽象化し、`currentTexture()` で現在フレームを返す。`isLive` が true の素材のときだけビューが連続描画する。
- **Surface**: 形状は Quad から始め、Mesh / Circle / Triangle を追加。入力側のクロップは Source の UV 空間で持つ。
- **Output**: ディスプレイは UUID (`CGDisplayCreateUUIDFromDisplayID`) で記憶し、再接続に耐える。出力ウィンドウは枠なし・`.screenSaver` レベル・キーにならない設定で、エディタのキーボード操作を奪わない。動画導入時に出力ウィンドウごとの `CADisplayLink` 駆動へ切り替える。
- **エディタ**: MadMapper と同じ Input / Output の 2 ペイン。左で入力素材のクロップ、右で出力側のワープを編集。
- **モジュール分割**:
  - `KasaneCore`（Swift Package）: データモデルと数学。AppKit / Metal に依存しない純粋 Swift。テスト対象。
  - `KasaneMapper`（App ターゲット）: AppKit / Metal / SwiftUI。レンダリングと UI。
  - 将来: `KasaneSources`（入力デバイス群）、`KasaneControl`（OSC / MIDI / DMX）。

## 5. 数学まわりのメモ

- **透視ワープ**: 単位正方形 → 4 点のホモグラフィ `H` を Heckbert の閉形式で求める（`KasaneCore.Homography`）。
  頂点シェーダーへは `H⁻¹ · (x, y, 1) = (u·w, v·w, w)` を同次テクスチャ座標として渡し、フラグメントで `uv = tc.xy / tc.z`。
  単純な 2 三角形 + 線形 UV では対角線に沿って歪むので、この方式を守る。
- **メッシュワープ**: 制御点グリッドを Catmull-Rom または双三次ベジェで評価して密なメッシュに落とす。
- **マスク**: ポリゴンをステンシルに描くか、マスクテクスチャに描いてフラグメントで乗算。
- **エッジブレンド**: 出力段でガンマ補正済みのランプを掛ける。

## 6. 先に潰す難所

1. 全画面出力が Dock / メニューバー / Spaces に負ける問題。`NSWindow.Level` と `collectionBehavior` の組み合わせを PoC で確定させる。
2. ディスプレイごとのリフレッシュレート差。出力ごとの `CADisplayLink`。
3. 動画のフレーム供給と描画ループの同期。`AVPlayerItemVideoOutput` を描画ごとにポーリングする方式で実装済み。`AVPlayerLooper` が複製するアイテムには出力が引き継がれないので `loopingPlayerItems` それぞれに付ける。
4. Metal のテスト。数学は純粋関数として `KasaneCore` に置いてユニットテスト、描画はスナップショット比較。
5. ライセンス確認: NDI SDK EULA、Syphon / HAP は BSD、Sparkle は MIT。

## 7. 参考にする OSS

- ofxPiMapper (openFrameworks, MIT): データモデルと操作感。
- MapMap (Qt, GPL): Input / Output 2 ペインの実装例。コードは参照のみ、流用しない。
- Splash (C++, GPL): 複数プロジェクターのブレンド処理。同上。

## 8. 開発環境

- プロジェクトの場所: `~/Developer/KasaneMapper`（iCloud 同期外。書類フォルダには置かない）。
- Xcode 26.x、Swift 6.3、macOS 26。Metal Toolchain は `xcodebuild -downloadComponent MetalToolchain` で別途取得。
- XcodeGen 2.46 (`brew install xcodegen`)。
- セットアップ手順は `README.md` を参照。

## 8.5 配布時の署名メモ

- いまは ad-hoc 署名 (`CODE_SIGN_IDENTITY = -`) で Hardened Runtime を切っている。ad-hoc のままだとライブラリ検証で同梱の Syphon / HAP が読めず、Release ビルドが起動しないため。
- Developer ID で署名するときは `ENABLE_HARDENED_RUNTIME = YES` に戻す。同梱フレームワークは埋め込み時に同じ ID で再署名されるので検証を通る。公証には `xcrun notarytool`、結果は `xcrun stapler staple` で DMG に付ける (付けないとオフラインの Mac で開けない)。
- Hardened Runtime を入れると、カメラとマイクは entitlement がないと使えなくなる (`NSCameraUsageDescription` / `NSMicrophoneUsageDescription` があっても使えない)。いまは entitlements ファイルがないので、`App/KasaneMapper.entitlements` を作って `com.apple.security.device.camera` と `com.apple.security.device.audio-input` (シェーダー素材の音声の入力、2026-10-22 から) を YES にし、`project.yml` のターゲットに `entitlements:` で指定する。
- NDI SDK の `libndi.dylib` を dlopen するようにしたら (17c)、NDI 側の署名なのでライブラリ検証で弾かれる。そのときは `com.apple.security.cs.disable-library-validation` も要る。
- 2026-10-22 に ad-hoc 署名のまま DMG を試作した。Release ビルドの `.app` を `ditto` で作業フォルダへ写し、`/Applications` へのシンボリックリンクと並べて `hdiutil create -volname "Kasane Mapper" -srcfolder <作業フォルダ> -format UDZO` (4.1MB)。取り出したアプリは起動したが、`spctl -a` の判定は rejected。
  受け取った人は、システム設定 > プライバシーとセキュリティの「このまま開く」か、`xattr -dr com.apple.quarantine` で開く。Apple Silicon、macOS 14 以降専用。
- 2026-12-14 に手順を `scripts/make-dmg.sh` にした (Release でビルドして `build/Kasane Mapper <版>.dmg` を作る。`--no-build` でビルドを飛ばす)。公証を入れるときはこのスクリプトに足す。
- 2026-12-14 に v0.1.0 を GitHub Releases に置いた (ad-hoc 署名のまま、`KasaneMapper-0.1.0.dmg`)。次の版は `project.yml` の `CFBundleShortVersionString` を上げてから `scripts/make-dmg.sh` で作り、`gh release create v<版> <dmg> --target <main の SHA>` で置く (資産名に空白があると GitHub が . に替えるので、`KasaneMapper-<版>.dmg` に名前を変えてから上げる)。
- ライセンスは GPL v3 (`LICENSE`)。同梱の Syphon と HapInAVFoundation (Snappy、Squish、YCoCg DXT を含む) の BSD などの条文は `THIRD-PARTY-NOTICES.txt` にそのまま写してある。
  2 つはアプリの Resources に入り、「Kasane Mapper について」に GPL の一文と著作権表示が出る (`AppDelegate.showAboutPanel`)。DMG にも `LICENSE.txt` と `THIRD-PARTY-NOTICES.txt` を並べる。
  サブモジュールを新しくしたり、ライブラリを足したりしたら `THIRD-PARTY-NOTICES.txt` を直す。

## 8.6 パフォーマンスのメモ (操作が重いと言われたときに見る)

計測は Release ビルドで `sample <pid> 4` を取り、メインスレッドの call graph を見る。Debug は Swift の最適化が切れていて数倍遅いので、体感の確認は Release で行う。

直したこと (2026-09):
- **描画は必要なときだけ**。以前は `MTKView` を 60fps で回し続けていて、描くものがなくても毎フレーム `currentDrawable` (drawable 待ち) でメインスレッドが止まっていた (動画再生中のアイドル時に 4 秒中 0.8 秒)。今は全ビューが `isPaused = true` / `enableSetNeedsDisplay = true` で、`MappingState` の `FrameClock` (CADisplayLink) が各素材の `hasNewFrame` を軽く問い合わせ、新しいフレームがあるときだけ `mappingStateDidAdvanceFrame` で `needsDisplay` を立てる。メインスレッドの稼働は約 35% → 約 2%。
- **ドラッグ中は SwiftUI を間引く**。`previewSurface` / `previewSource` は `mappingStateDidPreview` を送り、`StateObservation` は 0.15 秒に 1 回だけ再描画する。確定 (`updateSurface`) は必ず即時通知。
- **スライダーは `ValueSlider`**。ドラッグ中の値を自前で持ってツマミを追従させ、モデルにはプレビューとして流す。エッジブレンドは `OutputManager.previewOutput` で出力ウィンドウだけ更新し、確定時に 1 回だけ通知する (通知は書類の変更フラグとポップアップの作り直しを伴うので毎イベントは重い)。
- 頂点バッファは頂点数が同じなら 3 本のリングで使い回す (`SurfaceGeometry`)。メッシュの外周と格子線は形が変わったときだけ計算する (`MappingCanvasView.outlineCache`)。ディスプレイ一覧は `DisplayInfoCache`。

次に疑う場所: `MappingState.drawItems(for:)` (毎フレームの item 構築)、マスクのフェザー変更時の GPU 再描画、SwiftUI の `Form` 全体再評価。

## 9. 未決事項

- 正式なバンドル ID とドメイン。
- LED / DMX 機能の優先度（Phase 3 のまま後回しでよいか）。
- 自動キャリブレーション（構造化光）を本当にやるか。
- UI の見た目の方向性。ダーク基調で MadMapper と差別化したい。

## 9.5 初心者向け改善 (2026-09、docs/UX-RESEARCH.md の P0)

調査の結果を受けて入れたもの (すべて USAGE.md に記載):
- スナップ (他の面の角、出力枠の縁と中心。⌘ で一時解除、表示メニューでオン / オフ)
- 出力ペインのズーム / パン (ピンチ、⌘+スクロール、⌘0、空白ダブルクリック)。`StageTransform` で面・エッジブレンド・オーバーレイが同じ変換を通る
- サーフェスのロック (`Surface.isLocked`) と複製 (⌘D、⌥ドラッグ)
- ブラックアウト (⌘⇧B)、位置合わせパターン (⌘⇧T、割り当てを保つ)、輪郭だけ表示 (⌘⇧X)、出力にコントロールを表示 (⌘⇧D)
- 新しい面はテストパターンから始まる、サイドバーの「+」、新規書類の 3 手順カード、OUTPUT 見出しの接続状態
- Tab でハンドルをフォーカスし矢印キーとインスペクタの座標欄 (出力ピクセル) が対象にする

P1 で入れたもの (2026-09-20):
- 出力のタブ (つながっているディスプレイ + 書類に残っている出力)、面は出力ごと、出力の名前、見ただけの出力は保存しない (`outputsForSaving`)
- マスクの点の直接操作 (辺クリックで追加、ダブルクリックで削除、全体移動)、サイドバーの並べ替えを邪魔しないよう名前の編集は Return / 右クリック
- インスペクタをサイドバーと同じ角丸カードに (右もサイドバー扱い)。書類のタブは無効
- ズーム / パンを入力装置で分ける (ホイール = ズーム、中ボタン = パン、トラックパッドはピンチ / 2 本指)。phase の有無で見分ける
- 数値欄の式 (`ArithmeticExpression`)、出力ごとの明るさ (`OutputDisplay.brightness`)、集中モード (⌘⇧H)、入力ペインの切替 (⌘⇧I)、座標とズーム率の表示
- アプリ内ヘルプ (USAGE.md を同梱して WKWebView で表示)、自動保存、素材を書類のフォルダに集める
- 内蔵の生成素材 (`GeneratorSource`、シェーダー描画)、参考画像 (`MappingProject.referenceImage`)、素材のサムネイル / 使用枚数 / 欠損表示
- シーン (`Scene`、数字キーで呼び出し)、面ごとの縁のフェード (`Surface.edgeFade`)、テンプレートから新規 (箱 / 柱)

2026-09-26 に追加:
- 複数選択 (`selectedSurfaceIDs`、Shift+クリック、矩形選択、まとめて移動 / 微調整 / 削除)
- 図形 (`Surface.clipShape`: 三角 / 円 / 六角形。四隅の枠の内側をシェーダーで切り抜く。形の種類を増やさずに済ませた)
- 辺を曲げる (`MeshWarp.boundaryOnly`: 外周の制御点だけ動かし、内側は Coons 補間)

2026-09-26 に追加 (残りを一通り):
- 出力全体のマスク面 (黒の生成素材 + マスク)、プロジェクターを横に並べる一括設定 (重なり % → エッジブレンド幅と分割クロップ)、位置合わせパターンに出力名・解像度・動く線
- OSC (UDP 9000、`App/Remote/OSCServer.swift`、住所はインスペクタの項目名)、MIDI (固定割り当て)、Web リモコン (TCP 9001、iPhone / iPad のブラウザ)
- カメラで四隅を合わせる (グレイコードの構造化光) は一度入れたが、「最初は入れない」との判断でアプリから外した (コミット 5327854 を 11e7569 で revert)。
  必要になったら 11e7569 を revert して戻せる。実機での検証はしていない

これで docs/UX-RESEARCH.md の P0 〜 P2 のうち、カメラ校正以外は全部入った。

2026-10-18 に追加 (前回の「次の候補」と Phase 3 の残りを一通り):
- 面の回転 / 拡縮: 選択の外接矩形の外に回転のつまみ (丸) と拡縮のつまみ (四角)。回転は出力の縦横比で補正した空間で行う (`KasaneCore.ShapeTransform`)。
  インスペクタのボタン (90° / 1°、10% / 1%) とサーフェス > 90° 回転も。複数選択は全体の中心で
- 多角形 / 曲線の面: 輪郭は面のマスク 1 として持つ (形の種類を増やさない)。マスクに `isSmooth` (求心型 Catmull-Rom) を足し、曲線は `SurfaceMask.outline` で細かい折れ線にしてから塗る。
  カバレッジは 1024² に上げた。4 KB を超える頂点は `setVertexArray` でバッファにする
- シーンのフェード: `Scene.fadeDuration`。`SceneSurfaceState.interpolated(to:t:)` で不透明度と形 (同じ種類・同じ分割数なら点ごと) を補間し、
  `MappingState` のタイマーでプレビューとして流して最後に 1 つの Undo で確定。途中で別のシーンを呼ぶと、その時点を起点にする
- MIDI / OSC のラーン: `RemoteMappingTable` (トリガー → OSC と同じ住所) を UserDefaults に保存。初期値は以前の固定割り当て。出力 > MIDI / OSC の割り当て… の一覧で「ラーン」。
  値なしの明るさ / 不透明度は 0 と 1 の切替、シーンと再生は値 0 (ボタンを離したとき) では動かない
- Web リモコンの四隅ナッジ: `/surface/<名前>/select・nudge・rotate・scale` (OSC からも使える)。出力にコントロールを表示しているとき、選んだ角を白く出す
- ISF シェーダー素材: `ISFShader` (ヘッダーの JSON と入力) と `ISFMetalTranslator` (GLSL を 1 つの struct に包み、型名や mod / atan の違いをマクロと補助関数で埋める)。
  実行時に `makeLibrary(source:)` でコンパイルし 1920×1080 に描く (`ShaderSource`)。入力の値は `MediaSource.shaderValues`。同梱の例は書類に `builtin:` で記録する。
- ISF の画像入力と複数パス: 画像 (入力と `PASSES` の描き先) は struct のメンバー `ISFImage` (テクスチャと大きさ) にし、`IMG_NORM_PIXEL` などはマクロで上下を反転して読む。
  テクスチャの番号は `ISFShader.imageNames` の順 (画像の入力、描き先)。入力に選んだ素材は `MediaSource.shaderImageInputs` (入力の名前 → 素材の ID)。
  `MappingState.pollFrame` がシェーダーの入力の素材を先に進めてから描く (面に貼っていない素材も)。入力に使われている素材は `isSourceUsed` で外せなくする。
  描き先は 2 枚 (読む側と描く側) を持って描くたびに入れ替えるので、同じパスで自分の前の内容を読める (`PERSISTENT`)。`FLOAT` は rgba16Float。
  大きさの式は `ISFExpression` (`$WIDTH`、数値の入力、四則演算、floor / max など)。描く大きさは最初の画像の入力の素材に合わせる (ISF のエフェクトと同じ)。
  8 ビットの描き先は書き込みで 0...1 に収まるので、`gl_FragColor` の clamp はやめた (浮動小数のバッファに範囲外の値を残す)。
  例: rgbshift (1 パス)、trails (PERSISTENT の残像)、blur (半分の大きさの 2 パス)。音声入力、`IMPORTED`、`.vs` は 2026-10-22 に対応 (下)
- インスペクタのスライダー (`ValueSlider`): 数値のクリックで直接入力 (Return で確定、Esc でやめる、% 表示なら % として読む、範囲の端に寄せる)。
  シェーダーの入力は範囲の広さに合わせて桁数を変え、`"STEP": 1` (このアプリの拡張、`ISFShader.Input.step`) なら整数で止める。
  シェーダーのスライダーが離した位置に止まらなかったのは、ShaderSlider が MappingState を直接読んでいて描き直されず、仮の値を捨てたときに古い値へ戻っていたため。今の値を渡すようにした
- プリセットの見本: `scripts/render-preset-thumbnails.sh` が KasaneCore の Shader/*.swift と一緒にコンパイルして、各 .fs を 320×180 で 2.5 秒目まで描き
  `Fixtures/Shaders/Thumbnails/<名前>.jpg` にする (エフェクトの入力は Fixtures/test-image.png)。メニューの項目の絵と、プリセット映像のウィンドウ (`PresetBrowserWindowController`) で使う。
  ウィンドウはキーにならない浮いたパネルで、クリックで `KasaneDocument.applyPreset(_:after:)`。同じ面で続けて選ぶと前に試した素材と差し替え、使われなくなったら外す。
  エフェクトは試す前の素材 (`PresetTrial.baseSourceID`) にかける。プリセットを足したら見本を描き直す (テストで有無を確かめる)
- 素材の外し方: 素材の行をクリックで選べる (`MappingState.selectedLibrarySourceID`、面を選ぶと外れる。保存しない) ようにし、一覧の Delete (`onDeleteCommand`) と、
  サイドバーにフォーカスがあるときの ⌘⌫ (サーフェスを削除の項目が「ライブラリから外す」に変わる) で外す。素材 > 未使用の素材をすべて外す は 1 回の Undo で戻る。
  素材の行は MappingState を直接読むと描き直されず「未使用」が古いままだったので、使っている面の数 / 使用中か / 外せるかを値で渡す
- プリセット映像: 同梱の ISF を 50 本 (ジェネレーター 29、テストパターン 5、エフェクト 16) に増やし、素材 > プリセット映像 (ISF) に分類して並べる。
  分類は `ISFShader.presetGroup` (画像の入力があればエフェクト、`CATEGORIES` に "Test Pattern" ならテストパターン)。
  名前・説明・入力のラベルと選択肢の訳は `App/Shaders.xcstrings` (表の名前 "Shaders"、名前のキーは `preset:ファイル名`)。`ShaderSource.title(for:)` / `localized(_:)` で引き、自分の `.fs` はファイル名とヘッダーの英語のまま。
  KasaneCore のテストで、全プリセットの読み込み、訳の有無、(Mac では) Metal でのコンパイルを確かめる。プリセットを足したら Shaders.xcstrings に訳を足す
- テンプレート: 立方体の角 / パネル 3 枚 / 壁と床 / 丸い物 / アーチ。学生向けの手順 `docs/TUTORIAL.md` (GIF は Debug の操作注入とウィンドウの連続撮影で作った)
- 直した不具合: MIDI を受けた瞬間に落ちる (CoreMIDI のブロックが MainActor のクロージャとみなされ、別スレッドから呼ばれて Swift 6 の実行時チェックで停止)。
  面の選択を外すとウィンドウが縦に縮む (NSHostingController の sizingOptions がインスペクタの理想の大きさをウィンドウに伝えていた)
- 開発用: Debug ビルドの `DebugEventInjector` (`scripts/inject-events.swift` から操作を流し込む) と `-KasaneDebugScreen` (ウィンドウを決まった画面に置き、前面に出さない)
- ロゴとアプリアイコン (2026-10-19): 形と色は `scripts/make-logo.swift` にだけ書き、`Branding/` (原稿の SVG、平らな PNG、Icon Composer で描いた見本 PNG) と
  `App/AppIcon.icon` (Icon Composer の書類。層ごとの SVG と icon.json) を作り直す。Liquid Glass は層のまとまり (つまみの面 / 立方体 / 点線) ごとにかかる。
  icon.json の層とまとまりの並びは手前から奥。地の色は `fill` に書くとダークの指定が無視されるので、通常用とダーク用を両方 `fill-specializations` に並べる。
  見本は Icon Composer 同梱の `ictool` で書き出す (`--rendition Default / Dark / ClearLight / TintedDark` など)。
  `ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon` で actool が Assets.car に層の重なりと、macOS 15 以前向けの平らな絵 (16〜1024px) を入れる。
  CI は Xcode 16 なので `.icon` を扱えず、CI のビルドにはアイコンが付かない
- ワードマークと横組みのロゴ (2026-10-19): 書体は OFL の 4 案 (Outfit / Manrope / Zen Maru Gothic / Zen Kaku Gothic New ＋ しっぽり明朝 B1) を和紙と夜の地で見比べて選んだ。
  `scripts/make-logo.swift` が `Branding/Fonts/` の書体から Core Text で字を組み (`CTLine` の字形と位置を `CTFontCreatePathForGlyph` で輪郭にする)、SVG の path にする。
  大きさはマークの絵の高さ (つまみの縁まで) を基準にし、「Kasane Mapper」は 0.5 倍、「かさね」は 0.2 倍で字間 0.42 字。二行の上下の真ん中をマークの真ん中にそろえる。
  書き出すのは `kasane-wordmark(-dark).svg` (字だけ) と `kasane-logo(-dark).svg / .png` (横組み、PNG は 2 倍)。地は透明で、ダーク用は字が生成り、マークが夜の配色。
  書体は元のファイルが大きい (しっぽり明朝 B1 Bold は 15 MB) ので、fontTools で使う字だけに絞って OFL と一緒に置いた (予約名がないので名前は変えなくてよい)。
  字を足すときは元の書体を落として絞り直す (`Branding/Fonts/README.md`)

2026-10-20 に追加:
- 頂点で形を決める面 (`SurfaceShape.polygon(PolygonWarp)`)。サーフェスの追加の 三角 / 六角形 はこれになり、頂点 (3 / 6 個) をハンドルとして直接動かせる。
  `PolygonWarp` は頂点 (出力 NDC) と、それぞれに当たる面のパラメータ座標 (`params`、`ClipShape.triangle / hexagon.outline` と同じ凸多角形) を持つ。
  写像は「頂点に最小二乗で合わせた射影変換 (三角はアフィン)」の手前に、頂点のずれを平均値座標 (mean value coordinates) で配ったものを置く:
  `x(p) = H(Σ λᵢ(p) qᵢ)`、`qᵢ = H⁻¹(頂点ᵢ)`。頂点はぴったり合い、辺は直線 (平均値座標は辺の上で線形)、頂点が `params` の射影像なら H そのもの (遠近が正しい)。
  H が頂点の手前で地平線を越える (w ≤ 0) ときはアフィン、それも解けなければ恒等にして平均値座標だけで補間する。
  描画はメッシュと同じインデックス付き三角形 (重心から扇形に 8 段)。各頂点に 1/w を掛けた同次座標を渡すので、射影の分は三角形の中でも遠近どおり。
  逆変換 (マスクの点、出力 → パラメータ) はニュートン法。マスク、縁のフェード、クロップは四隅の面と同じパラメータ空間のまま使える。
  切り抜きの図形 (`clipShape`) は四角の面の機能として残し、頂点の面では「輪郭」「形」(四隅 / 辺を曲げる / メッシュ) の切り替えを出さない。
  シーンのフェードは `params` が同じ頂点の面同士で補間する。Web リモコンの角の番号 (0〜3) は頂点の番号として扱う (六角形の 5、6 番目は選べない)

2026-10-22 に追加 (ISF の残り):
- 音声の入力 (`audio` / `audioFFT`): `ISFShader.Input.Kind` に足し、画像と同じく `ISFImage` のメンバーにする (テクスチャの番号は `imageNames` = 画像と音声の入力 → `IMPORTED` → 描き先)。
  値は `ISFAudio` (KasaneCore、Apple の部品を使わない基数 2 の FFT): 波形は直近 1024 サンプルを 0.5 中心に、`audioFFT` は直近 2048 サンプルにハン窓をかけた振幅を
  -80 dB 〜 -10 dB → 0〜1 に並べる (1024 個)。`MAX` があればその個数に並べ直す (強さは範囲の最大を取る)。感度 (dB) は並べる前に掛ける。
  取り込みは `AudioInput` (アプリ): AVCaptureSession + AVCaptureAudioDataOutput (32 ビット浮動小数) で、機器ごとに 1 つを参照数で共有する。チャンネルは最大 2 (テクスチャの縦)。
  `ShaderSource` は最初に描くときに借り、一時停止・`stop()`・どの面にも映らなくなったとき (`MappingState.releaseUnusedAudioInputs`、状態が変わるたびにエフェクトの入力までたどる) に返す。
  テクスチャは r16Float を rrrr の swizzle で読ませ (ISF の音の画像はグレー)、3 枚を順に書き換える。機器と感度は `MediaSource.audioInputDeviceUID` / `audioInputGain` (decodeIfPresent)。
  インスペクタの「音声の入力」(機器、感度、メーター。メーターは TimelineView で 0.1 秒ごとに描き直す)。Info.plist に NSMicrophoneUsageDescription。
  機器の一覧は `AudioDevices.inputs()` (CoreAudio。入力の機器の UID は AVCaptureDevice の uniqueID と同じ)。Debug ビルドは `-KasaneDebugAudio tone` でマイクの代わりに合成音を流す (許可が要らない)
- `IMPORTED`: ISF 2 の辞書と ISF 1 の配列を読み、名前の順に並べる。`ShaderSource` が .fs のフォルダから MTKTextureLoader で読む (静止画と同じく sRGB 変換なし、左上原点)。キューブマップは読み込み時にエラー
- 頂点シェーダー (`.vs`): .fs と同じ名前の .vs を `ISFShader.vertexBody` に入れ、`ISFVertexShader` という別の struct に包む。`isf_vertShaderInit()` が `gl_Position` と `isf_FragNormCoord` を決める。
  `varying` の宣言 (コメントを除き、`a, b[3]` の並びと数字の要素数の配列も) を拾い、`ISFVaryings` に `isf_v_名前` (配列は要素ごと) を置いて頂点関数で写し、フラグメント関数で .fs のメンバーへ戻す。
  .vs にしか無い varying は写すだけ。頂点関数にもフレーム情報・入力の値・画像を渡す (`setVertexBytes` / `setVertexTextures`)。画像は頂点関数からも読めるよう `sample(..., level(0))` で読む (ミップマップは作らない)
- `DATE` (年、月、日、その日の秒) を `ISFFrame` に足した (それまでは 0 のままだった)
- プリセットに 音のスペクトル (sound-spectrum、横は 30 Hz〜12 kHz の対数) と 音の波形 (sound-wave) を足して 52 本。見本の絵は、スクリプトが合成音を ISFAudio で画像にして描く
- 素材を書類のフォルダに集める: `.vs` と `IMPORTED` の画像を .fs からの位置を保って一緒に写す。`../` で .fs のフォルダより上に出る画像は写せない (エラーにする)。同梱のプリセットは写さない
  (それまでは写していて、写した先では英語の名前になっていた)。写す先はまだ無いパスなので `standardizedFileURL` で比べない (実在するパスだけ /private/tmp が /tmp になり、食い違う)
- 手で試す見本: `Fixtures/ShaderSamples/` (corner-colors が .vs、imported-picture が IMPORTED)。KasaneCore のテストで Metal のパイプラインまで作れることを確かめる

次の候補:
1. DMX / Art-Net で LED や照明を出力の色に合わせる (機材が要る)
2. NDI SDK を入れて NDI を直接受ける
3. 配布の準備 (Developer ID 署名と公証、Sparkle、README、ライセンス)
4. ~~ISF の残り: `IMPORTED`、音声入力、頂点シェーダー~~ 済み (2026-10-22、上の実装メモ)。残りは、ネットで配られている ISF (VIDVOX の ISF-Files など) がどれくらい読めるかの確認と、
   読めなかったものの手当て。実機での確認 (本物のマイク、オーディオインターフェース、BlackHole) はユーザーに頼む
5. (保留) カメラ校正の実機検証
6. ~~ロゴの文字 (ワードマーク) と、DMG の背景やヘルプに置く横組みのロゴ~~ 済み (2026-10-19、上の実装メモ)。DMG の背景やヘルプへ置くのは 3 の配布の準備で

## 10. 直近のタスク

完了:
1. Phase 0: 四隅ワープ付きキャンバス。
2. Phase 0: 外部ディスプレイへの全画面出力ウィンドウ（Output メニュー、抜き差し追従、Esc で閉じる）。
3. Phase 0: 動画入力。`TextureSource` で素材を抽象化し、AVFoundation + `CVMetalTextureCache` でゼロコピー。`AVPlayerLooper` でループ。動画中は `MTKView` の内蔵ループで連続描画。

4. Phase 0: Syphon 入力。Syphon-Framework をサブモジュールにし、`scripts/build-syphon.sh` で macOS 14 向けにビルドした framework を埋め込む。Source > Syphon でサーバーを選択。確認用に自分がテストパターンを配信する Syphon サーバーも持つ（Phase 2 の Syphon 出力の足がかり）。Source > Flip Vertically で上下反転。

Phase 0 はここまでで完了。

Phase 1 完了分:
5. NSDocument ベースの保存と読込 (`.kasane` = JSON の `MappingProject`。保存パネルは `prepareSavePanel` で拡張子を見せる。NSDocument の既定だと「拡張子を非表示」の印が付き、Finder で名前だけになる)。Quad、素材（種類と相対パス / Syphon の app 名 + サーバー名）、出力ディスプレイの UUID、反転フラグ。ディスプレイ再接続時に出力を自動復帰。
6. Undo: Quad の移動 / 微調整 / リセットと上下反転を書類の UndoManager に登録。素材の差し替えは Undo に載せず変更フラグのみ。

8. 複数サーフェスと素材ライブラリ。`MappingState` がサーフェス配列 (奥→手前) と `MediaSource` 一覧 + 実行時 `TextureSource` を持つ。選択、追加 / 削除 / 並べ替え、素材割り当て、反転はすべて Undo 対応。描画はアルファブレンドで不透明度に対応 (UI は未実装)。入力クロップは `Homography.homogeneousTextureCoordinates` で数式のみ実装済み。

7. 3 列 UI。`NSSplitViewController` でサイドバー (SwiftUI `SidebarView`) | INPUT / OUTPUT (`NSSplitViewController` 入れ子) | インスペクタ (SwiftUI `InspectorView`)。`StateObservation` (`@Observable`) で `MappingState` の変更を SwiftUI に伝える。INPUT の `InputCanvasView` で入力クロップを 4 隅編集 (上下反転後の見た目で編集できる)。

9. 動画の音声。`MediaSource` にミュート / 音量 / 出力デバイス UID を持ち (既定値付きで後方互換)、`AVPlayer.audioOutputDeviceUniqueID` で出力先を切り替える。デバイス一覧は CoreAudio から列挙 (`AudioOutputDevices`)。

10. サイドバーの操作。`List.onMove` で並べ替え (表示は手前が上なのでモデルと添字を反転)、ダブルクリックで名前編集、`draggable` / `dropDestination` で素材をサーフェスへ割り当て、右クリックで未使用素材を外す (Undo 対応、実行時オブジェクトは一時退避)。

11. 出力ごとのサーフェス割り当て。出力は「登録」(`OutputDisplay`) と「表示中」(`isEnabled`) を分け、割り当ての一覧には接続中のディスプレイも並べて選んだ時点で登録する。`Surface.outputID` (nil = 全出力) をインスペクタや サーフェス > 出力に割り当て で設定し、出力ウィンドウは自分の `OutputDisplay.id` に載る面だけを描く。OUTPUT ペインは見出し右のポップアップで編集中の出力を選び、その出力のアスペクト比の枠 (stage) の中に縮めて描く。位置は枠の変換を通すだけで、射影の数式はそのまま使える。

Phase 1 はここまでで完了。

Phase 2:
12. 静止画素材。`ImageSource` が `MTKTextureLoader` で読み込む (sRGB 変換なし、原点左上)。Import Media… で動画と画像を同じ導線で扱う。

13. マスク。`SurfaceMask` (パラメータ空間の多角形、反転、ぼかし) を面ごとに複数持つ。`MaskRenderer` が GPU でカバレッジ (R8 512²) を作り (ステンシル反転の偶奇塗り + MPS ガウスぼかし + 乗算合成。CPU 版 `MaskRasterizer` は参照実装とテスト用)、フラグメントで面のパラメータ座標 (第 2 の同次座標) から参照して α に掛ける。出力ペインの編集モードで点を打つ。

14. メッシュワープ。`SurfaceShape.mesh(MeshWarp)`: 行×列の制御点 (出力 NDC)、Catmull-Rom (端は線形延長の仮点) または双一次で評価し、セルごとに 6 分割した三角形に分割して描く。クロップは頂点ごとに射影 (同次座標)、マスクは (u, v) をそのまま使う。逆変換はニュートン法。頂点バッファは `SurfaceGeometry` としてキャッシュし、プレビュー枠への縮小はシェーダーの係数で行う。

15. 色補正とブレンド。`Surface.color` (明るさ、コントラスト、彩度、ガンマ、色相を YIQ 回転) をフラグメントで適用し、premultiplied で出力。`Surface.blendMode` (通常 / 加算 / 乗算 / スクリーン) はブレンド係数の違うパイプラインを切り替える。

16. エッジブレンド。`OutputDisplay.edgeBlend` (左右上下の幅、ガンマ、カーブ) を出力ウィンドウの最後に全面の乗算パスで掛ける (Bourke の S 字カーブ)。出力ペインでも編集中の出力に対して同じパスを掛ける。

17a. カメラ入力。`CameraSource` (AVCaptureSession → BGRA → CVMetalTextureCache)。取り込みスレッドとメインスレッドの受け渡しは OSAllocatedUnfairLock。素材 > カメラ で選択、`SourceKind.camera` で保存。Info.plist に NSCameraUsageDescription。
17b. Syphon 出力。出力ウィンドウの drawable を commit 前に SyphonMetalServer で配信 (出力 > 出力を Syphon で配信)。配信中だけ framebufferOnly を切る。

次:
17c. NDI 入力。この Mac には NDI SDK for Apple が入っておらず (アプリ同梱の libndi.dylib は再配布不可)、当面は NDI Tools の NDI Virtual Input 経由でカメラとして受ける運用にする。SDK を入れるなら https://ndi.video/for-developers/ndi-sdk/ から取得し、`/Library/NDI SDK for Apple/lib/macOS/libndi.dylib` を dlopen する `NDISource` を追加する (受信は NDIlib_recv_capture_v2 で BGRA)。
17d. HAP。hap-in-avfoundation をサブモジュールにし `scripts/build-hap.sh` で framework を生成して埋め込む。`HapVideoSource` は AVPlayer を時計にして `AVPlayerItemHapDXTOutput` から DXT を取り、BC1 / BC3 / BC4 / BC7 のテクスチャに直接載せる。HapQ (YCoCg) は `hap_ycocg_fragment` の変換パスで RGBA にする。Hap / HapQ のフィクスチャは同梱の AVFtoHap で生成。

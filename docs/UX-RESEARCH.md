# マッピングソフト調査と Kasane Mapper の改善計画

2026-09 に、世の中のプロジェクションマッピングソフト (デスクトップ / iPad・タブレット / Web / 無料・教育向け) の操作性を調べ、
「マッピングソフトとしての最低限の機能を保ちつつ、制作を始めたばかりの学生でも迷わない」ための改善計画にまとめた。
調査は 6 つの観点 (定番デスクトップ、タブレット、無料・教育、日本語の初心者情報、不満と要望、新しいアプローチ) で Web を当たり、
14 本のアプリは公式マニュアルと App Store のレビューまで精読した。出典は各節に URL で示す。取得できなかったページは想像で補っていない。

## 1. 調査したソフト一覧

| 名前 | プラットフォーム | 価格 | 想定ユーザー | 一言でいう強み |
| --- | --- | --- | --- | --- |
| MadMapper 6 | macOS / Windows | 約 €449〜 (教育 30% 引) | プロ、大学の授業 | 四隅ハンドル + 矢印キー追い込み、テストパターンを最初に出す導線、スナップ / ロック / Tab 巡回 |
| Resolume Arena 7 | macOS / Windows | €799 | VJ、プロ | 1 ウィンドウ完結、スナップ、数式入力、テストカード、出力の一時オフ |
| HeavyM 2 | macOS / Windows | €199〜 (学生 50% 引) | 初心者、教育 | 「投影面に図形を描く」だけで始まる、Magnet 吸着、内蔵エフェクト |
| Millumin 5 | macOS | €399〜 (学生 €15/年) | 舞台 | 2 台目ディスプレイ自動選択、Show Controls in Output、頂点操作の共通ルール |
| QLab 5 | macOS | 無料版あり | 舞台 | W/A/S/D で制御点巡回、Region ごとのグリッド、Multi-Output ウィザード |
| Mapio 2 | Windows | 2 万円未満 | マッピング特化 | 隣接頂点の既定一体化、Snapshots、Quick Positioning、壊れない設計 |
| MapMap | macOS / Windows / Linux | 無料 (OSS) | 教育 | 12px の当たり判定、Sticky vertices、レイヤー行のロック / 複製、用語を初心者語彙に |
| Splash | Linux | 無料 (GPL) | 研究、多台数 | Tab で校正点巡回、白背景フラッシュ、Reprojection error 表示 |
| Lazy Lighting | iPhone / iPad / Android | 無料 + Pro | 初心者、家庭 | touch-first、角同士の weld スナップ、素材ゼロで始められる内蔵ビジュアル、34 言語 |
| SurfaBeam | iOS / Android / macOS / Windows | 無料 (透かし) / Pro | 初心者〜 | 「面を追加 → 角をドラッグ → 素材を貼る → 保存」のコアループ明示、接続状態の常時表示、Auto-Calibrate |
| Pro Mapper | iPhone / iPad / Mac | サブスク | 初心者 | Sticky Corners、遠近スライダー、面に貼り付く Drawing Mode、内蔵素材 |
| Optoma Projection Mapper (DynaMapper) | iOS / Android | 600 円 | 教育 (高校の実践例) | 「+ で四角 → ダブルタップで素材 → 四隅を合わせる」の 4 手順、図形テンプレート |
| Prspctv | iOS / Mac | ¥600 | 初心者 | 画面 1 枚、新規ポリゴンは必ずチェッカーボード、Lock Pos |
| PicoMap | iOS / Android | 無料 / 500 円 | 初心者 | 3 ステップ設計、Freeze / Blackout / Safe Scene / マスター強度 |
| Map Club | Web | 完全無料 | 学生 | X-ray モード、Shift 軸拘束、Fit to Media、単キーでパネル消し |
| 4mapper | Web | 無料 / €39 | 学校 | インストール不要、G でテストグリッド、レイヤーロック、教員テンプレート |
| ペコビジョン / Hapmap / LAMP | PC | 無料〜¥9,800 | 国内の初心者 | 「機能を絞って安く、日本語で」の国内需要 |

主な出典: https://docs.madmapper.com/ , https://resolume.com/support/en/advanced-output , https://help.heavym.net/ , https://help.millumin.com/ ,
https://qlab.app/docs/v5/ , https://visution.com/ , https://mapmapteam.github.io/ , https://sat-mtl.gitlab.io/documentation/splash/ ,
https://lazylighting.com/en/help/mapping , https://www.surfabeam.com/guide , https://apps.apple.com/us/app/pro-mapper-projection-mapping/id6756812601 ,
https://www.apex106.com/insight/ipad_projectionmapping/ , https://apps.apple.com/us/app/prspctv/id583007183 , https://utaverse.tokyo/picomap.html ,
https://map.club/features , https://4mapper.com/docs.php , https://www.value-press.com/pressrelease/221534

## 2. 初心者に効いている工夫

調べた範囲でほぼ全部のソフトに共通していたのは次の 8 点。Kasane Mapper もこれを土台にする。

1. **最初の成功までの手順を 3〜4 に圧縮し、UI でそのまま見せる**。SurfaBeam「面を追加 → 角をドラッグ → 素材を貼る → 保存」、PicoMap「繋ぐ → 4 点を合わせる → 素材を選ぶ」、Optoma「+ → ダブルタップで素材 → 四隅」。Map Club は空の書類に「Add your first layer!」の大きなボタンを出す。MadMapper は「テストパターンを出す → 全画面 → 四隅をマウスで寄せる → 矢印キーで詰める」を初回ガイドに固定している (https://madmapper.com/files/02-My%20First%20Video%20Mapping.pdf)。
2. **素材が無くても位置合わせから始められる**。新規面が最初からテストカード / チェッカーボード (MadMapper、Prspctv、Splash、Mapio の市松模様、Lazy Lighting の紫グリッド)。内蔵のジェネレーティブ素材やコンテンツパック (Lazy Lighting 100+、Pro Mapper、Optoma、PicoMap の CC 動画)。
3. **スナップが既定でオン**。角同士の吸着 (SurfaBeam のノードスナップ、Lazy Lighting の weld、Pro Mapper の Sticky Corners、HeavyM の Magnet、MapMap の Sticky vertices、Mapio の隣接頂点一体化)、出力枠の縁と中心への吸着 (Resolume、QLab)。修飾キーで一時解除。複数面を並べる学生課題で「隙間」「重なり」を無くす。
4. **細かく合わせるための道具が単キーで揃う**。矢印 1px / Shift 10px はほぼ標準 (Resolume、QLab、MadMapper、Lazy Lighting)。Tab / W・A・S・D で頂点を巡回 (MadMapper、QLab、Millumin、Splash、Mapio)。ズーム / パン / フィット (MadMapper ⌘0、Mapio N、MapMap、Millumin ⌘⌥F)。数値入力と式 (Resolume「/3」、Millumin、HeavyM)。
5. **投影面 (壁) を見ながら合わせられる**。出力側にハンドルや輪郭を描く (Millumin Show Controls in Output、Watchout Show Warp Points、HeavyM Cursor / Show Selection Highlight、MapMap の出力ウィンドウ上の直接編集、Mapio の出力オーバーレイ)。素材の中身が邪魔なときは輪郭だけを出す X-ray (Map Club、projmap)。
6. **事故を防ぐ**。面のロック (MadMapper、4mapper、MapMap、Prspctv Lock Pos)、本番中のブラックアウト / フリーズ / マスターフェーダー (PicoMap、Watchout、Millumin Freeze Outputs、Splash の白フラッシュ)、Undo が全操作に効く、最後の 1 面を消せない (Mapio)。
7. **「いま何をしているか」を常に示す**。常時表示のツールチップ行 (MadMapper、Resolume)、ステータスバーの座標とズーム率 (MapMap、Splash)、接続状態のチップ (SurfaBeam、Lazy Lighting)、モードに入ったときのヒント (4mapper、SurfaBeam の Tips)。
8. **日本語で、機能を絞る**。日本語 UI が無いことが初心者の最初の質問になっている (https://detail.chiebukuro.yahoo.co.jp/qa/question_detail/q1217313859)。国内の LAMP / Hapmap / ペコビジョンは「現場で使う最低限の機能を日本語で」を売りにし、MapMap は Paint→Source、Alpha→Opacity のように用語を初心者語彙へ改名した。

初心者が最初の 30 分でつまずくのは、ソフトの機能よりも「出力が出ない (ミラーリング、全画面にならない)」「プロジェクターの設置とフォーカス」「素材の作り方」で、
どの入門記事もそこから始まる (https://note.com/gimapapa/ , https://www.pc-koubou.jp/magazine/ , https://www.surfabeam.com/blogs/projection-mapping-with-smartphone)。
教育現場は「少人数・その日に完成・CG は作らない」で設計されている (プロジェクションマッピング協会の初級ワークショップ https://projection-mapping.jp/ 、宝塚大学、Epson プログラマッピング)。

## 3. タブレットアプリから学ぶ直接操作 (Mac への翻訳)

| タブレットでの操作 | Mac での対応 |
| --- | --- |
| 角を指でドラッグ、大きなハンドル | ハンドルの当たり判定を広く (MapMap は 12px、Kasane は 14pt) し、ホバーで強調。ズーム時もハンドルは同じ大きさ |
| ピンチでズーム、2 本指でパン | トラックパッドのピンチと ⌘+スクロールでズーム (カーソル中心)、スクロールでパン、⌘0 でフィット、空白のダブルクリックでフィット |
| 「すぐドラッグ = パン、長押し = 面の移動」(SurfaBeam) | Mac ではハンドル / 面の内側 / 空白で挙動を分ける (既存)。空白ドラッグは何もしないか、将来の矩形選択に残す |
| 角同士の weld / Sticky Corners | 他の面の角と出力枠の縁 / 中心に吸着、⌘ 押下で解除、吸着中はガイド線 |
| 「+」で形を選んで置く | サイドバーの見出しに「+」、置いた面は出力中央にテストパターン付きで現れる |
| 面をダブルタップで素材を選ぶ (Optoma) | 面をダブルクリックで素材メニュー (将来)。いまは ⌘I とドラッグ&ドロップ |
| Hide UI / Live Mode | 1 キーでサイドバーとインスペクタを同時に畳む「集中モード」 |
| Freeze / Blackout / マスター強度 | ⌘⇧B でブラックアウト、出力ごとの輝度スライダー |
| 内蔵ビジュアル | テストパターンに加えて、素材無しで動く簡単な生成素材 (P1) |

## 4. Kasane Mapper の現状との差分

できていること: Input / Output の 2 ペイン (業界の共通言語)、新規書類に Surface 1 + テストパターン、Output メニューで選ぶだけの全画面出力と UUID での復帰、
矢印 1px / Shift 10px、Undo、日本語 UI、相対パス保存、HAP、Syphon / カメラ / NDI 入力、メッシュワープ、マスク、エッジブレンド、軽い描画 (2026-09 の性能修正)。

足りないこと (調査で「ほぼ全ソフトにある」と分かったもの): スナップ、ズーム / パン、面のロック、複製、ブラックアウト、割り当てを保ったままのテストパターン表示、
輪郭だけ表示 (X-ray)、出力側へのハンドル表示、Tab での頂点巡回と座標の数値入力、初回の手順ガイド、接続状態の表示、ステータス行、図形テンプレート、内蔵素材、シーン。

## 5. 改善バックログ

### P0 (すぐやる。実装順)

1. **スナップ**: ドラッグ中の角 / 制御点 / 面全体を、他の面の角、出力枠の縁と中心に吸着 (8pt)。吸着中は白いガイド線とハンドル強調。⌘ を押しながらで解除。表示メニューにオン / オフ。参考: HeavyM Magnet、MapMap Sticky vertices、Resolume。規模: 小。効果: 複数面の継ぎ目が合う。
2. **出力ペインのズームとパン**: ピンチ / ⌘+スクロールでカーソル中心にズーム (25〜800%)、スクロールでパン、⌘0 でフィット、空白ダブルクリックでフィット。ハンドルの大きさは一定。参考: MadMapper、Mapio、Lazy Lighting のガイド「粗く合わせてからズームで角を詰める」。規模: 中。
3. **面のロック**: `Surface.isLocked` (decodeIfPresent、既定 false)。サイドバーの鍵アイコン、インスペクタのトグル、サーフェスメニュー。ロック中はハンドル非表示 + ヒットテスト除外 + 矢印キー無効。Undo 対応。参考: MadMapper、4mapper、Prspctv。規模: 小。
4. **複製** (⌘D と ⌥ドラッグ): 形 / 素材 / 色 / マスクを保ったまま少しずらして複製し選択。参考: Resolume、MapMap、Pro Mapper。規模: 小。
5. **ブラックアウトと位置合わせパターン**: 出力メニューに「ブラックアウト」(⌘⇧B、全出力を黒に) と「位置合わせパターンを表示」(⌘⇧T、割り当てを保ったまま全面をテストパターンに)。「輪郭だけ表示 (X-ray)」(X) は出力ペインだけ。参考: PicoMap、Mapio、Map Club。規模: 小。
6. **新規面の既定**: 追加した面は出力中央にテストパターン付きで置き、サイドバー見出しの「+」からも追加できる。参考: Prspctv、Splash、Lazy Lighting。規模: 小。
7. **頂点のフォーカスと数値欄**: Tab / Shift+Tab で選択中の面の角 (メッシュなら制御点) を巡回し、矢印キーはフォーカス頂点に効く (ホバー依存をやめる)。インスペクタの「ジオメトリ」にフォーカス頂点の X / Y (出力ピクセル) を出す。参考: MadMapper、QLab、Millumin、Mapio。規模: 中。
8. **初回ガイドと接続状態**: 出力ペインに「1. 出力メニューでプロジェクターを選ぶ → 2. 四隅をドラッグ → 3. ⌘I で素材を読み込む」のカードを出し、最初のドラッグで消す。出力ペインの見出しに接続状態 (出力なし / 出力中: 名前) を出す。参考: Map Club、SurfaBeam、MadMapper の初回ガイド。規模: 小。
9. **出力にコントロールを表示**: 出力メニューのトグルで、出力ウィンドウにも選択中の面の輪郭とハンドルを描く (キー入力は奪わない)。参考: Millumin、HeavyM、MapMap。規模: 小。

### P1 (次)

- 数値欄で式を受け付ける (`1920/3`)。参考: Resolume、Millumin。
- 図形テンプレート (三角 / 円 / 六角形) と「辺を曲げる」軽量ワープ (4×4 メッシュの前段)。参考: Optoma、Lazy Lighting、SurfaBeam。
- 素材一覧にサムネイル、使用数バッジ、欠損マーク、解像度。参考: MadMapper、Millumin、MapMap。
- 複数選択 (Shift+クリック、矩形) と一括移動。参考: Resolume、Map Club。
- 集中モード (1 キーでサイドバーとインスペクタを畳む)、入力ペインだけ畳む切替。参考: 4mapper、MapMap。
- 出力ごとの輝度 (マスターフェーダー)。参考: Map Club、PicoMap。
- シーン (各面の表示 / 不透明度 / 形のスナップショットに名前を付けて数字キーで呼ぶ)。参考: 4mapper、Mapio Snapshots、MadMapper Scenes。
- 内蔵の生成素材 (単色、グラデーション、ストライプ、ノイズ、時計)。参考: Lazy Lighting、Pro Mapper。
- 出力ペインの背景に現場写真を敷く。参考: HeavyM、Map Club、MadMapper。
- テンプレート書類 (1 台 / 2 台エッジブレンド / 柱)、ヘルプメニューから USAGE を開く、ショートカット一覧ウィンドウ、本番前チェックリスト。参考: MadMapper、QLab、HeavyM、4mapper。
- ステータス行 (マウス下の要素の 1 行説明、座標、ズーム率、fps)。参考: MadMapper、MapMap、Splash。
- 素材を書類のフォルダに集める、自動保存。参考: HeavyM Collect & Save、MadMapper、Map Club。
- テストパターンに出力名 / 解像度 / 動く線を焼き込む。参考: Resolume、MapMap、QLab。

### P2 (将来)

- Web カメラでの自動キャリブレーション (グレイコード投影 → CameraSource で撮影)。専用ハードに依存しない形でのみ。参考: Lightform の終了、SurfaBeam Auto-Calibrate、procam-calibration。
- iPhone / iPad をリモコンにする (OSC、`/surface/<名前>/opacity` のような読める住所)。参考: QLab Remote、MadMapper OSCQuery、Splash。
- 面に貼り付く描画レイヤー、画像マスク (ステンシル)、グループ、タイムライン / キュー。参考: Pro Mapper、MadMapper、Millumin。

## 6. あえてやらないこと

- **サブスクや保存の制限**。タブレット勢の最大の不満は課金と保存制限 (SurfaBeam、Lazy Lighting のレビュー)。Kasane は無料で保存を制限しない。
- **内蔵エフェクトの大量投入**。HeavyM 型は「HeavyM の使い方しか身に付かない」と評される。素材制作は別のツールに任せ、Syphon / NDI / カメラで受ける方針を保つ。
- **専用ハード前提の自動化**。Lightform は 2022 年に終了。カメラ校正は手持ちの Web カメラで完結する形になるまでやらない。
- **機能をモードの奥に隠す**。Pro Mapper の「add corner が隠れている」批判の逆を行く。P0 の項目はメニューとサイドバーとキャンバスの 3 箇所から届くようにする。
- **1 ペイン化**。Input / Output の 2 ペインは業界の共通言語 (MadMapper、Isadora、Resolume、Mapio) なので維持し、狭い画面では入力ペインを畳めるようにする。

## 7. 出典一覧 (抜粋)

- MadMapper: https://docs.madmapper.com/madmapper/6/ , https://madmapper.com/files/01-Introduction%20to%20the%20User%20Interface.pdf , https://madmapper.com/files/02-My%20First%20Video%20Mapping.pdf
- Resolume: https://resolume.com/support/en/advanced-output , https://resolume.com/support/en/input-selection
- HeavyM: https://help.heavym.net/hc/en-us/articles/4407417552914-The-Magnet , https://help.heavym.net/hc/en-us/articles/4407417515026-The-Cursor
- Millumin: https://help.millumin.com/docs/playback/mapping/ , https://help.millumin.com/docs/general/shortcuts/ , https://help.millumin.com/docs/display/outputs/
- QLab: https://qlab.app/docs/v5/video/video-output/ , https://qlab.app/docs/v5/general/preparing-your-mac/
- Mapio: https://visution.com/dl/Mapio%20manual%20(English).pdf
- MapMap: https://mapmapteam.github.io/en/ , https://github.com/mapmapteam/mapmap
- Splash: https://sat-mtl.gitlab.io/documentation/splash/
- Lazy Lighting: https://lazylighting.com/en/help/mapping , https://lazylighting.com/en/faq
- SurfaBeam: https://www.surfabeam.com/guide , https://www.surfabeam.com/faq , https://www.surfabeam.com/blogs/free-projection-mapping-software
- Pro Mapper: https://apps.apple.com/us/app/pro-mapper-projection-mapping/id6756812601
- Optoma Projection Mapper: https://www.apex106.com/insight/ipad_projectionmapping/ , https://note.com/ (高校教員の実践記事)
- Prspctv: https://apps.apple.com/us/app/prspctv/id583007183 , https://apps.apple.com/jp/app/prspctv/id583007183
- PicoMap: https://utaverse.tokyo/picomap.html
- Map Club: https://map.club/features , https://map.club/blog/top-5
- 4mapper: https://4mapper.com/docs.php , https://4mapper.com/projection-mapping-education/
- 日本の初心者情報: https://note.com/gimapapa/ , https://www.pc-koubou.jp/magazine/ , https://projection-mapping.jp/ , https://zenn.dev/yoshii0110 , https://qiita.com/akagane99
- 教育: https://www.epson.jp/products/bizprojector/software/programapping/ , https://fh-potsdam.github.io/doing-projection-mapping/ , https://kids.gakken.co.jp/teacher/programming/programapping/
- 自動キャリブレーション: https://lightform.com/blog/close-of-business , https://github.com/kamino410/procam-calibration

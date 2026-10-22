# Fixtures

手動テスト用の素材。

- `test-loop.mp4`: ffmpeg の `testsrc2` で生成した 4 秒・960×540・30fps の H.264。タイムスタンプが動くので、再生とループの確認に使う。
- `test-hap.mov` / `test-hapq.mov`: 同じ内容を Hap / HapQ に変換した 2 秒のクリップ (`External/build/tools/AVFtoHap` で生成)。
- `sample.kasane`: 上の動画を相対パスで参照し、右上の角を動かしたサンプル書類。ダブルクリックで開ける。
- `Shaders/*.fs`: ISF のプリセット 52 本 (ジェネレーター、テストパターン、エフェクト)。アプリに同梱され、素材 > プリセット映像 (ISF) に並ぶ。訳は `App/Shaders.xcstrings`、見本の絵は `Shaders/Thumbnails/` (`scripts/render-preset-thumbnails.sh` で描き直す)。KasaneCore のテストで読み込み、訳の有無、Metal でのコンパイルを確かめている。
- `ShaderSamples/`: プリセットにしない ISF の見本。`corner-colors.fs` / `.vs` は頂点シェーダー (四隅の色と配列の varying)、`imported-picture.fs` は `IMPORTED` (横の `picture.png` を読む)。File > Import Media… で読み込んで試す。

再生成:

```bash
ffmpeg -y -f lavfi -i "testsrc2=size=960x540:rate=30" -t 4 -pix_fmt yuv420p -c:v libx264 -preset veryfast -crf 24 -movflags +faststart Fixtures/test-loop.mp4
```

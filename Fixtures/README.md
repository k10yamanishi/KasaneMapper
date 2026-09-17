# Fixtures

手動テスト用の素材。

- `test-loop.mp4`: ffmpeg の `testsrc2` で生成した 4 秒・960×540・30fps の H.264。タイムスタンプが動くので、再生とループの確認に使う。

再生成:

```bash
ffmpeg -y -f lavfi -i "testsrc2=size=960x540:rate=30" -t 4 -pix_fmt yuv420p -c:v libx264 -preset veryfast -crf 24 -movflags +faststart Fixtures/test-loop.mp4
```

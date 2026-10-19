# Branding/Fonts

ワードマーク (`scripts/make-logo.swift`) が字の輪郭を取り出すための書体。どちらも SIL Open Font License 1.1 で、予約名 (Reserved Font Name) はない。
ロゴの SVG / PNG では字を輪郭にしてあるので、表示するのにこの書体は要らない。

| ファイル | 元の書体 | 入っている字 |
| --- | --- | --- |
| `ZenKakuGothicNew-Bold-Subset.ttf` | Zen Kaku Gothic New Bold (google/fonts の `ofl/zenkakugothicnew`) | ASCII (U+0020〜007E) |
| `ShipporiMinchoB1-Bold-Subset.ttf` | しっぽり明朝 B1 Bold (google/fonts の `ofl/shipporiminchob1`) | かさね重 |

元のファイルは大きい (しっぽり明朝 B1 Bold は 15 MB) ので、使う字だけに絞って置いている。ライセンスは `*-OFL.txt`。
字を足すときは https://github.com/google/fonts から元の書体を落とし、fontTools で絞り直す。

```bash
pyftsubset ZenKakuGothicNew-Bold.ttf --unicodes=U+0020-007E --layout-features='*' --name-IDs='*' --name-languages='*' --name-legacy --notdef-outline --output-file=ZenKakuGothicNew-Bold-Subset.ttf
pyftsubset ShipporiMinchoB1-Bold.ttf --text=かさね重 --layout-features='*' --name-IDs='*' --name-languages='*' --name-legacy --notdef-outline --output-file=ShipporiMinchoB1-Bold-Subset.ttf
```

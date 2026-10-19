#!/bin/bash
# 同梱のプリセット (Fixtures/Shaders/*.fs) の見本画像を Fixtures/Shaders/Thumbnails/ に描き直す。Mac のみ。
# プリセットを足したり見た目を変えたりしたら実行する。名前を渡すとそのプリセットだけ描く (例: fire tunnel)。
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUILD="$HOME/Library/Caches/KasaneMapper/preset-thumbnails"
mkdir -p "$BUILD"
swiftc -O -o "$BUILD/render" "$ROOT"/Packages/KasaneCore/Sources/KasaneCore/Shader/*.swift "$ROOT/scripts/preset-thumbnails/main.swift"
"$BUILD/render" "$ROOT/Fixtures/Shaders" "$ROOT/Fixtures/test-image.png" "$@"

#!/bin/zsh
# クローン直後のセットアップ: サブモジュール取得 → Syphon ビルド → Xcode プロジェクト生成
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
git -C "$ROOT" submodule update --init --recursive
"$ROOT/scripts/build-syphon.sh"
"$ROOT/scripts/build-hap.sh"
(cd "$ROOT" && xcodegen generate)
echo "Done. open $ROOT/KasaneMapper.xcodeproj"

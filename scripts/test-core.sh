#!/bin/zsh
# KasaneCore のテストを実行する。
# ビルド中間物はリポジトリ内に作らず、Caches 側に置く。
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SCRATCH="$HOME/Library/Caches/KasaneMapper/KasaneCore-build"
exec swift test --package-path "$ROOT/Packages/KasaneCore" --scratch-path "$SCRATCH" "$@"

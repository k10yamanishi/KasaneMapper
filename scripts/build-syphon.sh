#!/bin/zsh
# Syphon.framework をサブモジュールのソースから macOS 14 向けにビルドして External/build に置く。
# Syphon の Xcode プロジェクトは deployment target が未設定 (= SDK と同じ) なので、
# アプリ側の対応 OS に合わせてここで明示する。
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$ROOT/External/Syphon-Framework"
OUT="$ROOT/External/build"

if [ ! -f "$SRC/Syphon.xcodeproj/project.pbxproj" ]; then
  echo "Syphon submodule is missing; running git submodule update --init"
  git -C "$ROOT" submodule update --init --recursive
fi

mkdir -p "$OUT"
xcodebuild -project "$SRC/Syphon.xcodeproj" -target Syphon -configuration Release \
  MACOSX_DEPLOYMENT_TARGET=14.0 ARCHS=arm64 ONLY_ACTIVE_ARCH=NO \
  CODE_SIGNING_ALLOWED=NO \
  SYMROOT="$OUT/intermediates" CONFIGURATION_BUILD_DIR="$OUT" \
  -quiet build

echo "Built: $OUT/Syphon.framework"
# 情報表示だけなので、見つからなくても失敗にしない
otool -l "$OUT/Syphon.framework/Syphon" | grep -A2 "LC_BUILD_VERSION" | grep -E "minos|sdk" | sed 's/^ */  /' || true

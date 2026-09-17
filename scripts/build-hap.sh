#!/bin/zsh
# HapInAVFoundation.framework をサブモジュールのソースから macOS 14 向けにビルドして External/build に置く。
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$ROOT/External/hap-in-avfoundation"
OUT="$ROOT/External/build"

if [ ! -f "$SRC/HapInAVFoundation.xcodeproj/project.pbxproj" ]; then
  echo "hap-in-avfoundation submodule is missing; running git submodule update --init --recursive"
  git -C "$ROOT" submodule update --init --recursive
fi

mkdir -p "$OUT"
xcodebuild -project "$SRC/HapInAVFoundation.xcodeproj" -target HapInAVFoundation -configuration Release \
  MACOSX_DEPLOYMENT_TARGET=14.0 ARCHS=arm64 ONLY_ACTIVE_ARCH=NO \
  CODE_SIGNING_ALLOWED=NO \
  OTHER_LDFLAGS='$(inherited) -Wl,-dead_strip_dylibs' \
  SYMROOT="$OUT/hap-intermediates" CONFIGURATION_BUILD_DIR="$OUT" \
  -quiet build

# プロジェクトは Sparkle をリンクしているが使っていないので、-dead_strip_dylibs で参照を落とす。
# snappy と squish の dylib は使うので残り、アプリに同梱する。
echo "Built: $OUT/HapInAVFoundation.framework"
# 情報表示だけなので、見つからなくても失敗にしない
otool -l "$OUT/HapInAVFoundation.framework/HapInAVFoundation" | grep -A2 "LC_BUILD_VERSION" | grep -E "minos" | sed 's/^ */  /' || true

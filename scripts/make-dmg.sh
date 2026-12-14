#!/bin/zsh
# 配布用の DMG を作る。Release でビルドし、アプリ・/Applications へのリンク・ライセンス一式を並べて
# build/Kasane Mapper <版>.dmg に書き出す (build/ は Git 管理外)。
#   scripts/make-dmg.sh            ビルドしてから作る
#   scripts/make-dmg.sh --no-build ビルド済みの Release の .app から作る
# 署名は project.yml の設定のまま (今は ad-hoc)。Developer ID の署名と公証は docs/PLAN.md 8.5。
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

XCODEBUILD=(xcodebuild -project KasaneMapper.xcodeproj -scheme KasaneMapper -configuration Release)
if [[ "${1:-}" != "--no-build" ]]; then
  xcodegen generate --quiet
  "${XCODEBUILD[@]}" -quiet build
fi

PRODUCTS="$("${XCODEBUILD[@]}" -showBuildSettings 2>/dev/null | awk -F' = ' '/ BUILT_PRODUCTS_DIR = /{print $2; exit}')"
APP="$PRODUCTS/Kasane Mapper.app"
[[ -d "$APP" ]] || { echo "Release build not found: $APP" >&2; exit 1; }

# アプリに同梱したライセンスが今のリポジトリのものと同じか (古いビルドで作らないため)
for f in LICENSE THIRD-PARTY-NOTICES.txt; do
  cmp -s "$f" "$APP/Contents/Resources/$f" || { echo "$f in the app is missing or out of date; build again" >&2; exit 1; }
done

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT

ditto "$APP" "$STAGE/Kasane Mapper.app"
ln -s /Applications "$STAGE/Applications"
# Finder で開けるように .txt を付ける
cp LICENSE "$STAGE/LICENSE.txt"
cp THIRD-PARTY-NOTICES.txt "$STAGE/THIRD-PARTY-NOTICES.txt"

mkdir -p build
DMG="build/Kasane Mapper $VERSION.dmg"
rm -f "$DMG"
hdiutil create -quiet -volname "Kasane Mapper" -srcfolder "$STAGE" -format UDZO "$DMG"
echo "Created: $ROOT/$DMG ($(du -h "$DMG" | cut -f1 | tr -d ' '))"

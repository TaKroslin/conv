#!/bin/bash
# 打 DMG：暂存目录 + Applications 软链 → hdiutil UDZO → 校验
set -euo pipefail
cd "$(dirname "$0")/.."

APP="out/Conv.app"
DMG="out/Conv-1.0.dmg"
STAGE="out/dmg-stage"

[ -d "$APP" ] || { echo "先跑 scripts/build.sh" >&2; exit 1; }

echo "==> 准备暂存目录"
rm -rf "$STAGE" "$DMG"
mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"

echo "==> 生成 DMG"
hdiutil create \
  -volname "Conv" \
  -srcfolder "$STAGE" \
  -ov -format UDZO \
  -quiet \
  "$DMG"

echo "==> 校验"
hdiutil verify "$DMG" >/dev/null && echo "DMG 校验通过"
rm -rf "$STAGE"

echo "==> 产物"
ls -lh "$DMG" | awk '{print "  " $9 "  " $5}'
echo "  安装：open ${DMG}，把 Conv 拖进 Applications"

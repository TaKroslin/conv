#!/bin/bash
# 用 Apple 官方 Icon Composer 工具链生成 App 图标：
#   Resources/AppIcon.icon  --(ictool, 官方渲染/Liquid Glass)-->  1024 PNG
#   --(sips + iconutil, 官方工具)-->  AppIcon.icns
set -euo pipefail
cd "$(dirname "$0")/.."

ICON_DOC="Resources/AppIcon.icon"
ICTOOL="/Applications/Xcode.app/Contents/Applications/Icon Composer.app/Contents/Executables/ictool"
OUT_PNG="out/AppIcon-1024.png"
ICONSET="out/AppIcon.iconset"

if [ ! -x "$ICTOOL" ]; then
  echo "✗ 未找到 Icon Composer 的 ictool（需要 Xcode 26+）" >&2
  exit 1
fi
if [ ! -d "$ICON_DOC" ]; then
  echo "✗ 缺少 $ICON_DOC" >&2
  exit 1
fi

echo "==> ictool 渲染 Liquid Glass 图标"
"$ICTOOL" "$ICON_DOC" \
  --export-image --output-file "$OUT_PNG" \
  --platform macOS --rendition Default \
  --width 1024 --height 1024 --scale 1 \
  --design-generation 27

echo "==> 生成 iconset（ictool 的 16-bit 母版转 8-bit 再缩放，体积小很多）"
rm -rf "$ICONSET"
mkdir -p "$ICONSET"
for spec in "16 16x16" "32 16x16@2x" "32 32x32" "64 32x32@2x" \
            "128 128x128" "256 128x128@2x" "256 256x256" "512 256x256@2x" \
            "512 512x512" "1024 512x512@2x"; do
  size=${spec%% *}; name=${spec#* }
  if command -v magick >/dev/null 2>&1; then
    magick "$OUT_PNG" -resize "${size}x${size}" -depth 8 -strip \
      -define png:compression-level=9 "$ICONSET/icon_${name}.png" 2>/dev/null
  else
    sips -z "$size" "$size" "$OUT_PNG" --out "$ICONSET/icon_${name}.png" >/dev/null
  fi
done

echo "==> iconutil 打包 .icns"
if [ -n "${1:-}" ]; then
  iconutil -c icns "$ICONSET" -o "$1"
  echo "   → $1"
fi

#!/bin/bash
# 组包：swift build → 拼 .app → 生成图标 → ad-hoc 签名
set -euo pipefail
cd "$(dirname "$0")/.."

APP_NAME="Conv"
BUNDLE="out/${APP_NAME}.app"
VERSION="1.0"

echo "==> 编译（release）"
swift build -c release
BIN_DIR="$(swift build -c release --show-bin-path)"
BIN="${BIN_DIR}/${APP_NAME}"
[ -x "$BIN" ] || { echo "找不到可执行文件：$BIN" >&2; exit 1; }

echo "==> 组装 ${BUNDLE}"
rm -rf "$BUNDLE"
mkdir -p "${BUNDLE}/Contents/MacOS" "${BUNDLE}/Contents/Resources"
cp "$BIN" "${BUNDLE}/Contents/MacOS/${APP_NAME}"
cp Resources/Info.plist "${BUNDLE}/Contents/Info.plist"

echo "==> 生成图标（Icon Composer 官方管线）"
ICTOOL="/Applications/Xcode.app/Contents/Applications/Icon Composer.app/Contents/Executables/ictool"
if [ -x "$ICTOOL" ] && [ -d Resources/AppIcon.icon ]; then
  scripts/make-icon.sh "${BUNDLE}/Contents/Resources/AppIcon.icns"
else
  echo "  ! 没有 Icon Composer，退回 CoreGraphics 生成"
  rm -rf out/AppIcon.iconset
  swift scripts/make-icon.swift out/AppIcon.iconset
  if [ -d out/AppIcon.iconset ]; then
    iconutil -c icns out/AppIcon.iconset -o "${BUNDLE}/Contents/Resources/AppIcon.icns"
  fi
fi

echo "==> 校验 Info.plist"
plutil -lint "${BUNDLE}/Contents/Info.plist" >/dev/null

echo "==> ad-hoc 签名（本机无开发者证书）"
codesign --force --sign - --options runtime --timestamp=none "${BUNDLE}"
codesign --verify --deep --strict "${BUNDLE}" && echo "签名校验通过"

echo "==> 产物"
du -sh "$BUNDLE"
echo "  启动：open ${BUNDLE}"

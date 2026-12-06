#!/bin/bash
# 无头烟雾测试：用真实文件跑遍每条转换路由，验证输出是真文件
set -uo pipefail
cd "$(dirname "$0")/.."

BIN="out/Conv.app/Contents/MacOS/Conv"
if [ ! -x "$BIN" ]; then
  echo "先跑 scripts/build.sh" >&2
  exit 1
fi

WORK="$(mktemp -d "${TMPDIR:-/private/tmp}/convsmokeXXXXXXXX")"
trap 'rm -rf "$WORK"' EXIT

PASS=0
FAIL=0
ok() { PASS=$((PASS + 1)); printf '  ✓ %s\n' "$1"; }
no() { FAIL=$((FAIL + 1)); printf '  ✗ %s — %s\n' "$1" "$2"; }

check_file() { # 名称 路径 最小字节
  local name="$1" path="$2" min="${3:-100}"
  if [ ! -s "$path" ]; then no "$name" "文件为空或不存在"; return; fi
  local size
  size=$(stat -f%z "$path")
  if [ "$size" -lt "$min" ]; then no "$name" "只有 ${size} 字节"; return; fi
  ok "$name (${size} 字节)"
}

echo "==> 造测试素材"
# 找一个带 python-docx / python-pptx 的解释器（本机 DSH 运行时或系统 python 均可）
find_py() {
  for c in "$HOME/.dsh/dsh-runtimes/dsh-primary-runtime/dependencies/python/bin/python3" \
           /opt/homebrew/bin/python3 python3; do
    command -v "$c" >/dev/null 2>&1 || continue
    "$c" -c "import docx, pptx" >/dev/null 2>&1 && { printf '%s' "$c"; return 0; }
  done
  return 1
}
PY=$(find_py || true)
if [ -n "$PY" ]; then
$PY - "$WORK" <<'PYEOF' 2>/dev/null || echo "  ! python 素材跳过"
import sys, openpyxl
from docx import Document
from pptx import Presentation
work = sys.argv[1]
d = Document(); d.add_heading('烟雾测试', 1); d.add_paragraph('这段文字应该出现在 PDF 里。')
d.save(f"{work}/sample.docx")
p = Presentation(); s = p.slides.add_slide(p.slide_layouts[1]); s.shapes.title.text = '幻灯片'
p.save(f"{work}/sample.pptx")
wb = openpyxl.Workbook(); ws = wb.active; ws.append(['A', 'B']); ws.append([1, 2])
wb.save(f"{work}/sample.xlsx")
PYEOF
else
  echo "  ! 没有带 python-docx 的解释器，Office 素材跳过"
fi

if command -v magick >/dev/null; then
  magick -size 400x300 gradient:green-darkgreen "$WORK/photo.png" 2>/dev/null
  magick -size 200x200 xc:'#7CC09B' "$WORK/tile.png" 2>/dev/null
  magick -size 640x220 xc:white -font /System/Library/Fonts/Supplemental/Arial.ttf \
    -pointsize 56 -fill black -annotate +40+130 "OCR Test 2026" "$WORK/text.png" 2>/dev/null
fi
printf '# 标题\n\n正文 **粗体** 与 `代码`。\n\n- 列表项\n' > "$WORK/doc.md"
printf '纯文本第一行\n第二行\n' > "$WORK/plain.txt"

echo "==> 图像"
if [ -f "$WORK/photo.png" ]; then
  "$BIN" --convert "$WORK/photo.png" --to jpeg >/dev/null 2>&1
  check_file "png → jpeg" "$WORK/photo.jpeg" 1000
  "$BIN" --convert "$WORK/photo.png" "$WORK/tile.png" --to pdf >/dev/null 2>&1
  check_file "多图 → pdf" "$WORK/photo.pdf" 1000
  "$BIN" --convert "$WORK/photo.png" --to webp >/dev/null 2>&1
  check_file "png → webp (CLI)" "$WORK/photo.webp" 300
else
  echo "  - 跳过：没有 magick"
fi

echo "==> PDF"
if [ -f "$WORK/photo.pdf" ]; then
  "$BIN" --convert "$WORK/photo.pdf" --to png >/dev/null 2>&1
  check_file "pdf → png" "$WORK/photo.png" 500
fi

echo "==> 文本"
"$BIN" --convert "$WORK/doc.md" --to pdf >/dev/null 2>&1
check_file "md → pdf" "$WORK/doc.pdf" 1000
"$BIN" --convert "$WORK/plain.txt" --to pdf >/dev/null 2>&1
check_file "txt → pdf" "$WORK/plain.pdf" 1000
if [ -f "$WORK/doc.pdf" ] && command -v pdftotext >/dev/null; then
  if pdftotext "$WORK/doc.pdf" - 2>/dev/null | grep -q "标题"; then
    ok "md → pdf 文字可提取"
  else
    no "md → pdf 文字可提取" "抽不到标题"
  fi
  "$BIN" --convert "$WORK/doc.pdf" --to txt >/dev/null 2>&1
  check_file "pdf → txt（文字层）" "$WORK/doc.txt" 5
fi

echo "==> OCR"
if [ -f "$WORK/text.png" ]; then
  "$BIN" --convert "$WORK/text.png" --to txt >/dev/null 2>&1
  if [ -s "$WORK/text.txt" ] && grep -qi "OCR" "$WORK/text.txt"; then
    ok "png → txt（Vision OCR）"
  else
    no "png → txt（Vision OCR）" "识别结果不对"
  fi
fi

echo "==> Office"
if [ -f "$WORK/sample.docx" ]; then
  "$BIN" --convert "$WORK/sample.docx" --to pdf >/dev/null 2>&1
  check_file "docx → pdf（LibreOffice）" "$WORK/sample.pdf" 1000
  cp "$WORK/sample.pptx" "$WORK/slides.pptx"
  "$BIN" --convert "$WORK/slides.pptx" --to pdf >/dev/null 2>&1
  check_file "pptx → pdf（LibreOffice）" "$WORK/slides.pdf" 1000
fi

echo "==> 音视频"
if command -v ffmpeg >/dev/null; then
  ffmpeg -v error -f lavfi -i testsrc=d=2:s=320x240 \
    -f lavfi -i "sine=frequency=440:duration=2" \
    -c:v libx264 -pix_fmt yuv420p -c:a aac -shortest "$WORK/clip.mp4" -y 2>/dev/null
  "$BIN" --convert "$WORK/clip.mp4" --to m4a >/dev/null 2>&1
  check_file "视频 → m4a（AVFoundation 抽音轨）" "$WORK/clip.m4a" 1000
  "$BIN" --convert "$WORK/clip.mp4" --to mp3 >/dev/null 2>&1
  check_file "视频 → mp3（ffmpeg）" "$WORK/clip.mp3" 1000
  "$BIN" --convert "$WORK/clip.mp4" --to mov >/dev/null 2>&1
  check_file "mp4 → mov（AVFoundation）" "$WORK/clip.mov" 1000
else
  echo "  - 跳过：没有 ffmpeg"
fi

echo "==> 电子书"
if command -v pandoc >/dev/null && command -v ebook-convert >/dev/null; then
  pandoc "$WORK/doc.md" -o "$WORK/book.epub" 2>/dev/null
  "$BIN" --convert "$WORK/book.epub" --to mobi >/dev/null 2>&1
  check_file "epub → mobi（calibre）" "$WORK/book.mobi" 500
else
  echo "  - 跳过：缺少 pandoc 或 calibre"
fi

echo
echo "结果：PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ] || exit 1

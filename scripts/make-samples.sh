#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SEVEN="$ROOT/Vendor/7zz"
WORK="$ROOT/.build/Samples"
OUT="$ROOT/Samples"

rm -rf "$WORK"
mkdir -p "$WORK/设计资料/界面稿" "$WORK/设计资料/字体" "$WORK/项目备份/源代码" "$WORK/加密资料"
rm -f "$OUT/设计资料.zip" "$OUT/项目备份.7z" "$OUT/项目备份.tar.gz" "$OUT/加密资料.7z"
mkdir -p "$OUT"

cat > "$WORK/设计资料/说明.txt" <<'EOF'
ArchiveX 示例压缩包
===================

这个压缩包里包含多层文件夹，可以在 ArchiveX 预览窗口中展开查看。

- 选择「界面稿」文件夹后点击“解压”，只会解压这个文件夹。
- 选中单个文件后按空格，可用快速预览查看内容。
EOF

cat > "$WORK/设计资料/界面稿/颜色规范.md" <<'EOF'
# 颜色规范

- 主色： #3366FF
- 强调色： #00B3A4
- 背景色： #F5F7FA
- 正文色： #1F2937
EOF

cat > "$WORK/设计资料/界面稿/按钮文案.txt" <<'EOF'
打开压缩包
解压所选项目
全部解压
在 Finder 中显示
EOF

cat > "$WORK/设计资料/字体/授权说明.txt" <<'EOF'
此示例文件用于演示 ArchiveX 的目录树与选择性解压功能。
EOF

python3 - "$WORK/设计资料/界面稿/预览示意图.png" <<'PY'
import sys
from PIL import Image, ImageDraw
w, h = 900, 560
im = Image.new("RGB", (w, h), "#F3F6FB")
d = ImageDraw.Draw(im)
d.rounded_rectangle((40, 40, w-40, h-40), radius=22, fill="white", outline="#DDE5F2", width=2)
d.rounded_rectangle((40, 40, 270, h-40), radius=22, fill="#EAF0FA")
for i, y in enumerate((100, 150, 200)):
    d.rounded_rectangle((70, y, 220, y+24), radius=7, fill="#C9D7EE" if i else "#8FA9D6")
d.rounded_rectangle((300, 90, 830, 150), radius=10, fill="#EDF2FA")
d.rounded_rectangle((300, 175, 830, 460), radius=14, outline="#D7E2F2", width=2)
d.text((330, 205), "ArchiveX Preview", fill="#33507A")
d.line((300, 250, 830, 250), fill="#E2E9F4", width=2)
for i, y in enumerate((280, 325, 370, 415)):
    d.rounded_rectangle((325, y, 430 + i*60, y+18), radius=5, fill="#DCE6F5")
    d.rounded_rectangle((610, y, 790, y+18), radius=5, fill="#E9EFF9")
im.save(sys.argv[1])
PY

dd if=/dev/urandom of="$WORK/设计资料/预览素材.bin" bs=1024 count=512 2>/dev/null

cat > "$WORK/项目备份/README.md" <<'EOF'
# 项目备份

演示 7Z 格式的浏览、选择性解压和完整性测试。
EOF

cat > "$WORK/项目备份/源代码/main.swift" <<'EOF'
import Foundation
print("Hello, ArchiveX")
EOF

cat > "$WORK/项目备份/源代码/Archive.swift" <<'EOF'
struct Archive {
    let name: String
    let size: Int64
}
EOF

cat > "$WORK/加密资料/私密笔记.txt" <<'EOF'
这是一个使用密码 archivex 加密的 7Z 示例。
EOF

cat > "$WORK/加密资料/账号清单.txt" <<'EOF'
示例内容，不包含真实账号。
EOF

(
    cd "$WORK"
    "$SEVEN" a -tzip -mx=5 "$OUT/设计资料.zip" "设计资料" >/dev/null
    "$SEVEN" a -t7z -mx=5 "$OUT/项目备份.7z" "项目备份" >/dev/null
    COPYFILE_DISABLE=1 /usr/bin/tar -czf "$OUT/项目备份.tar.gz" \
        --exclude=.DS_Store --exclude=__MACOSX --exclude='._*' --exclude='*/._*' \
        --exclude=.Spotlight-V100 --exclude=.Trashes --exclude=.fseventsd \
        "设计资料"
    "$SEVEN" a -t7z -mx=5 -parchivex -mhe=on "$OUT/加密资料.7z" "加密资料" >/dev/null
)

echo "Samples written to $OUT:"
ls -lh "$OUT"
echo "Password for 加密资料.7z: archivex"

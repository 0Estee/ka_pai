#!/usr/bin/env python
"""把石头卡照片裁成游戏贴图（由 tools/card-textures.mjs 调用，别单独跑）。

照片是商家/作者抠好的透明 PNG（石板外的背景已透明），所以这里只要：
  1. 按 alpha 通道找石板的实际外框（阈值 8，再外扩 2px 免得切到边缘）；
  2. 等比例缩到 400 宽（400 宽在手机上：手牌 ~230 物理像素、详情 ~300，够用）；
  3. 存成带透明的 WebP（石板形状、圆角都留着，界面上直接按原样贴）。

用法：
  python tools/card-textures.py <plan.json> <out_dir> [--sheet <png>]
"""

import json
import os
import sys

from PIL import Image

ALPHA_CUT = 8      # 低于这个 alpha 视为背景
PAD = 2            # 外框再放大 2px
WEBP_METHOD = 4    # 4 是质量和耗时的平衡点（6 在 Pillow 上每张要 11 秒，慢到没法用）


def trim(im):
    a = im.getchannel("A").point(lambda v: 255 if v > ALPHA_CUT else 0)
    box = a.getbbox()
    if box is None:
        return im
    x0, y0, x1, y1 = box
    x0 = max(0, x0 - PAD)
    y0 = max(0, y0 - PAD)
    x1 = min(im.width, x1 + PAD)
    y1 = min(im.height, y1 + PAD)
    return im.crop((x0, y0, x1, y1))


def main():
    if len(sys.argv) < 3:
        print(__doc__)
        return 1
    plan_path, out_dir = sys.argv[1], sys.argv[2]
    sheet_path = None
    if "--sheet" in sys.argv:
        sheet_path = sys.argv[sys.argv.index("--sheet") + 1]

    with open(plan_path, "r", encoding="utf-8") as f:
        plan = json.load(f)
    width = int(plan.get("width", 400))
    items = plan["items"]
    os.makedirs(out_dir, exist_ok=True)

    total = 0
    made = 0
    thumbs = []
    for it in items:
        src = it["src"]
        if not os.path.exists(src):
            print(f"  缺文件 {src}")
            continue
        im = Image.open(src).convert("RGBA")
        im = trim(im)
        h = max(1, round(width * im.height / im.width))
        im = im.resize((width, h), Image.LANCZOS)
        dst = os.path.join(out_dir, it["id"] + ".webp")
        im.save(dst, "WEBP", quality=80, method=4)
        size = os.path.getsize(dst)
        total += size
        made += 1
        if sheet_path and made % 1 == 0:
            t = im.copy()
            t.thumbnail((160, 400), Image.LANCZOS)
            thumbs.append(t)

    print(f"[贴图] 生成 {made} 张，共 {total / 1048576:.1f} MB（平均 {total / max(1, made) / 1024:.0f} KB）")

    if sheet_path and thumbs:
        cols = 7
        cw = max(t.width for t in thumbs) + 8
        ch = max(t.height for t in thumbs) + 8
        rows = (len(thumbs) + cols - 1) // cols
        sheet = Image.new("RGBA", (cols * cw, rows * ch), (22, 28, 39, 255))
        for i, t in enumerate(thumbs):
            x = (i % cols) * cw + (cw - t.width) // 2
            y = (i // cols) * ch + (ch - t.height) // 2
            sheet.paste(t, (x, y), t)
        sheet.save(sheet_path)
        print(f"[贴图] 缩略图墙 {sheet_path}")
    return 0


if __name__ == "__main__":
    sys.exit(main())

#!/usr/bin/env python3
"""生成 cjplay 改包专用资源目录 Resources/ModAssets.xcassets（AppIcon + 白底 LaunchImage），
供 CI 用 actool 编译成 Assets.car 后替换进 cjplay IPA（默认桌面图标变为 cjplay）。

用法: python Scripts/make_mod_assets.py
"""
import json
import os
import shutil
import sys

from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "Resources", "Assets.xcassets", "AppIcon.appiconset")
DST = os.path.join(ROOT, "Resources", "ModAssets.xcassets")


def write_json(path, obj):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        json.dump(obj, f, ensure_ascii=False, indent=2)
        f.write("\n")


def main() -> int:
    if os.path.isdir(DST):
        shutil.rmtree(DST)
    write_json(os.path.join(DST, "Contents.json"), {"info": {"author": "xcode", "version": 1}})

    # AppIcon：沿用工程里已合规的 1024 不透明图标（single-size）
    ai = os.path.join(DST, "AppIcon.appiconset")
    os.makedirs(ai)
    shutil.copyfile(os.path.join(SRC, "icon-1024.png"), os.path.join(ai, "icon-1024.png"))
    write_json(os.path.join(ai, "Contents.json"), {
        "images": [{
            "filename": "icon-1024.png",
            "idiom": "universal",
            "platform": "ios",
            "size": "1024x1024",
        }],
        "info": {"author": "xcode", "version": 1},
    })

    # LaunchImage：cjplay 品牌启动图（透明底 + 居中圆角应用图标）。
    # BieCuiLe 的 LaunchScreen storyboard 沿用 Flutter 模板：UIImageView 100×100 pt，scaleAspectFit 显示 LaunchImage。
    li = os.path.join(DST, "LaunchImage.imageset")
    os.makedirs(li)
    icon = Image.open(os.path.join(SRC, "icon-1024.png")).convert("RGBA")
    images = []
    for scale, px in (("1x", 100), ("2x", 200), ("3x", 300)):
        name = "LaunchImage.png" if scale == "1x" else "LaunchImage@%s.png" % scale
        canvas = Image.new("RGBA", (px, px), (0, 0, 0, 0))
        glyph = int(round(px * 0.84))
        glyph_img = icon.resize((glyph, glyph), Image.LANCZOS)
        mask = Image.new("L", (glyph, glyph), 0)
        ImageDraw.Draw(mask).rounded_rectangle((0, 0, glyph - 1, glyph - 1), radius=int(round(glyph * 0.2237)), fill=255)
        glyph_img.putalpha(mask)
        off = (px - glyph) // 2
        canvas.alpha_composite(glyph_img, (off, off))
        canvas.save(os.path.join(li, name), "PNG")
        images.append({"filename": name, "idiom": "universal", "scale": scale})
    write_json(os.path.join(li, "Contents.json"), {"images": images, "info": {"author": "xcode", "version": 1}})
    print("ModAssets.xcassets generated at", DST, "（AppIcon + 品牌 LaunchImage 100/200/300）")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

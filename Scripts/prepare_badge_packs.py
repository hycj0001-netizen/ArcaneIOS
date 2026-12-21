#!/usr/bin/env python3
"""把 Arcane APK 里的内置线路徽章包还原成 Resources/badge-builtin/。

用法:
    python Scripts/prepare_badge_packs.py <Arcane APK 路径> [输出目录]

做的事:
  1. 展开 assets/badge-builtin/（5 个包：Gold / Obsidian / Glow Bar / Elite / VoidXO Tinted）
  2. 生成 icon-map.json：packId -> ruleId -> 本地图标相对路径
     - Glow Bar 图标按 imageURL 文件名命名（icons/8k.png）
     - 其余包图标是内容寻址（<sha256(imageURL)>.img）
  3. 校验每个规则都能在本地找到图标，缺一个就失败
"""
import hashlib
import json
import os
import sys
import zipfile

PREFIX = "assets/badge-builtin/"

# 与 Android BadgeSeed.PACKS 对齐（id, 名称, 远程订阅地址, 规则集, 图标目录）
PACKS = [
    ("xp-f830", "Gold", "https://xperience-app.com/badges/f830e0ea-e943-4c47-9ea4-320c08902060.json",
     "packs/xp-f830.json", "icons-xp-f830"),
    ("xp-f4f7", "Elite", "https://xperience-app.com/badges/f4f7d4b4-a432-403f-be8e-db1718ba3993.json",
     "packs/xp-f4f7.json", "icons-xp-f4f7"),
    ("glow", "Glow Bar", "https://raw.githubusercontent.com/farizmohd70/FR-Badges/main/badges-glow-bar.json",
     "glow.json", "icons"),
    ("xp-1e22", "VoidXO Tinted", "https://xperience-app.com/badges/1e22f204-70f9-4342-a730-71f8ac2dd870.json",
     "packs/xp-1e22.json", "icons-xp-1e22"),
    ("obsidian", "Obsidian", "https://raw.githubusercontent.com/jyotiprakash101/nuvio-badge-kit/main/obsidian.json",
     "packs/obsidian.json", "icons-obsidian"),
]


def basename(url: str) -> str:
    return url.split("?", 1)[0].rstrip("/").rsplit("/", 1)[-1]


def main() -> int:
    if len(sys.argv) < 2:
        print(__doc__)
        return 2
    apk = sys.argv[1]
    here = os.path.dirname(os.path.abspath(__file__))
    out = sys.argv[2] if len(sys.argv) > 2 else os.path.normpath(os.path.join(here, "..", "Resources", "badge-builtin"))

    z = zipfile.ZipFile(apk)
    members = {n: i for n, i in ((n, z.getinfo(n)) for n in z.namelist()) if n.startswith(PREFIX) and not n.endswith("/")}

    # 1. 原样展开
    written = 0
    for name, info in members.items():
        rel = name[len(PREFIX):]
        dest = os.path.join(out, rel)
        os.makedirs(os.path.dirname(dest), exist_ok=True)
        with open(dest, "wb") as f:
            f.write(z.read(info))
        written += 1

    # 2. 图标映射
    icon_map = {}
    for pid, _name, _url, pack_json, icons_dir in PACKS:
        pack = json.loads(z.read(PREFIX + pack_json).decode("utf-8"))
        dir_files = {n[len(PREFIX) + len(icons_dir) + 1:] for n in members if n.startswith(PREFIX + icons_dir + "/")}
        mapping = {}
        missing = []
        for rule in pack.get("filters", []):
            url = rule.get("imageURL") or ""
            if not url:
                continue
            digest = hashlib.sha256(url.encode("utf-8")).hexdigest() + ".img"
            if digest in dir_files:
                mapping[rule["id"]] = icons_dir + "/" + digest
            elif basename(url) in dir_files:
                mapping[rule["id"]] = icons_dir + "/" + basename(url)
            else:
                missing.append(rule["id"])
        if missing:
            print("%s: %d 个规则缺少本地图标，例如 %s" % (pid, len(missing), ", ".join(missing[:5])))
            return 1
        icon_map[pid] = mapping
        print("%-10s %-15s rules=%3d icons=%3d" % (pid, _name, len(pack.get("filters", [])), len(mapping)))

    with open(os.path.join(out, "icon-map.json"), "w", encoding="utf-8", newline="\n") as f:
        json.dump(icon_map, f, ensure_ascii=False, sort_keys=True)
        f.write("\n")

    total = sum(os.path.getsize(os.path.join(dp, fn)) for dp, _dn, fns in os.walk(out) for fn in fns)
    print("已写出 %d 个文件，共 %.1f MB -> %s" % (written + 1, total / 1048576.0, out))
    return 0


if __name__ == "__main__":
    sys.exit(main())

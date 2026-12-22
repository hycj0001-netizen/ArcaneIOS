#!/usr/bin/env python3
"""以 BieCuiLe-1.2.0-ios.ipa 为底包，加入 ArcaneIOS 的资源型功能，输出可直接重签的改包 IPA。

用法:
    python Scripts/biecuile_arcane_mod.py <BieCuiLe-1.2.0-ios.ipa> <ArcaneIOS目录> <输出.ipa>

v1 加入的内容（不改动 Flutter AOT 代码，界面沿用 BieCuiLe）：
  1. 线路徽章包：把 ArcaneIOS 的 Gold / Elite / Glow Bar / VoidXO Tinted 四套离线徽章包
     （共 553 条规则、855 个图标）按「id / 名称 / 模式」去重后并入 BieCuiLe 内置的
     assets/badges/obsidian/pack.json，新增图标放入 assets/badges/obsidian/，
     并同步更新 AssetManifest.bin（Flutter release 必须注册的新资源）。
  2. Arcane 应用图标：从 ArcaneIOS 的 1024 图标生成 192×192 webp，追加到
     assets/app_icons/icons.json（分组 Arcane），在 BieCuiLe 的「应用图标」中多一个 Arcane 选项。
  3. 不修改：Dart AOT 代码、Info.plist（名称/包名/版本保持 BieCuiLe 原样）、签名（需重签）。
"""
import json
import os
import struct
import sys
import zipfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import biecuile_asset_manifest as manifest_codec  # noqa: E402

APP_PREFIX = "Payload/Runner.app/"
FA = APP_PREFIX + "Frameworks/App.framework/flutter_assets/"
BADGE_DIR = FA + "assets/badges/obsidian/"
PACK_PATH = BADGE_DIR + "pack.json"
MANIFEST_PATH = FA + "AssetManifest.bin"
ICONS_JSON = FA + "assets/app_icons/icons.json"

# (包 id, 短前缀, 规则 JSON, 图标目录, 中文名)
ARCANE_PACKS = [
    ("xp-f830", "gold", "packs/xp-f830.json", "icons-xp-f830", "Gold"),
    ("xp-f4f7", "elite", "packs/xp-f4f7.json", "icons-xp-f4f7", "Elite"),
    ("glow", "glow", "glow.json", "icons", "Glow Bar"),
    ("xp-1e22", "voidxo", "packs/xp-1e22.json", "icons-xp-1e22", "VoidXO Tinted"),
]


def norm(s):
    return " ".join(str(s or "").lower().split())


def safe_id(s):
    return "".join(c if (c.isalnum() or c in "-_") else "_" for c in str(s))


def sniff_ext(data: bytes, fallback: str) -> str:
    if data[:8] == b"\x89PNG\r\n\x1a\n":
        return ".png"
    if data[:4] == b"RIFF" and data[8:12] == b"WEBP":
        return ".webp"
    return fallback


def main() -> int:
    if len(sys.argv) < 4:
        print(__doc__)
        return 2
    src_ipa, arcane_dir, out_ipa = sys.argv[1], sys.argv[2], sys.argv[3]
    badge_root = os.path.join(arcane_dir, "Resources", "badge-builtin")
    icon_map = json.load(open(os.path.join(badge_root, "icon-map.json"), encoding="utf-8"))
    zin = zipfile.ZipFile(src_ipa)
    names = set(zin.namelist())

    # ---------- 1. 合并徽章规则 ----------
    pack = json.loads(zin.read(PACK_PATH).decode("utf-8"))
    base_filters = pack["filters"]
    base_groups = pack["groups"]
    existing_ids = {r["id"] for r in base_filters}
    existing_names = {norm(r["name"]) for r in base_filters}
    existing_pairs = {(norm(r["name"]), r.get("pattern")) for r in base_filters}
    group_ids = {g["id"] for g in base_groups}
    new_icon_files = {}      # 相对 FA 的路径 -> bytes
    added_rules = []
    added_groups = []
    stats = {}
    skipped = 0
    for pid, short, rel_json, icons_dir, title in ARCANE_PACKS:
        pj = json.load(open(os.path.join(badge_root, rel_json), encoding="utf-8"))
        gmap = {g["id"]: g for g in pj.get("groups", [])}
        added = 0
        for r in pj.get("filters", []):
            if not r.get("isEnabled"):
                continue
            n = norm(r.get("name"))
            if r["id"] in existing_ids or n in existing_names or (n, r.get("pattern")) in existing_pairs:
                skipped += 1
                continue
            icon_rel = icon_map.get(pid, {}).get(r["id"])
            if not icon_rel:
                skipped += 1
                continue
            icon_path = os.path.join(badge_root, icon_rel)
            if not os.path.isfile(icon_path):
                skipped += 1
                continue
            data = open(icon_path, "rb").read()
            ext = sniff_ext(data, os.path.splitext(icon_rel)[1] or ".webp")
            fname = "arcane_%s_%s%s" % (short, safe_id(r["id"]), ext)
            new_icon_files["assets/badges/obsidian/" + fname] = data
            gid = r.get("groupId")
            if gid and gid not in group_ids:
                g = gmap.get(gid)
                if g:
                    pack["groups"].append(dict(g))
                    group_ids.add(gid)
                    added_groups.append(gid)
            new_id = "arcane-%s-%s" % (short, r["id"])
            i = 2
            while new_id in existing_ids:
                new_id = "arcane-%s-%s-%d" % (short, r["id"], i)
                i += 1
            nr = dict(r)
            nr["id"] = new_id
            nr["imageURL"] = "asset:assets/badges/obsidian/" + fname
            base_filters.append(nr)
            existing_ids.add(new_id)
            existing_names.add(n)
            existing_pairs.add((n, r.get("pattern")))
            added_rules.append((title, r["id"], r.get("name")))
            added += 1
        stats[title] = added
    pack["name"] = "Obsidian + Arcane"
    pack_bytes = json.dumps(pack, ensure_ascii=False, separators=(",", ":")).encode("utf-8")

    # ---------- 2. Arcane 应用图标选项 ----------
    from PIL import Image
    src_icon = os.path.join(arcane_dir, "Resources", "Assets.xcassets", "AppIcon.appiconset", "icon-1024.png")
    tmp_icon = os.path.join(os.path.dirname(os.path.abspath(out_ipa)), "_arcane_app_icon.webp")
    im = Image.open(src_icon).convert("RGBA").resize((192, 192), Image.LANCZOS)
    im.save(tmp_icon, "WEBP", quality=92)
    arcane_icon_bytes = open(tmp_icon, "rb").read()
    os.remove(tmp_icon)
    icons_json = json.loads(zin.read(ICONS_JSON).decode("utf-8"))
    icons = icons_json.setdefault("icons", [])
    if not any(i.get("id") == "arcane" for i in icons):
        icons.append({"id": "arcane", "name": "Arcane", "group": "Arcane"})
    icons_bytes = json.dumps(icons_json, ensure_ascii=False, indent=1).encode("utf-8")

    # ---------- 3. AssetManifest.bin ----------
    manifest = manifest_codec.loads(zin.read(MANIFEST_PATH))
    added_assets = []
    for rel in list(new_icon_files.keys()) + ["assets/app_icons/arcane.webp"]:
        if rel not in manifest:
            manifest[rel] = [{"asset": rel}]
            added_assets.append(rel)
    manifest_bytes = manifest_codec.dumps(manifest)

    # ---------- 4. 写新 IPA ----------
    mods = {
        PACK_PATH: pack_bytes,
        MANIFEST_PATH: manifest_bytes,
        ICONS_JSON: icons_bytes,
    }
    adds = {}
    adds["Payload/Runner.app/Frameworks/App.framework/flutter_assets/assets/app_icons/arcane.webp"] = arcane_icon_bytes
    for rel, data in new_icon_files.items():
        adds[FA + rel] = data

    if os.path.exists(out_ipa):
        os.remove(out_ipa)
    zout = zipfile.ZipFile(out_ipa, "w", zipfile.ZIP_DEFLATED)
    written = set()
    for item in zin.infolist():
        name = item.filename
        if name in written:
            continue
        if name in mods:
            data = mods[name]
        else:
            data = zin.read(name)
        zi = zipfile.ZipInfo(name, date_time=item.date_time)
        zi.compress_type = item.compress_type
        zi.external_attr = item.external_attr
        zi.internal_attr = item.internal_attr
        zi.create_system = item.create_system
        zout.writestr(zi, data)
        written.add(name)
    for name, data in adds.items():
        if name in written:
            continue
        zi = zipfile.ZipInfo(name, date_time=(2026, 12, 22, 0, 0, 0))
        zi.compress_type = zipfile.ZIP_DEFLATED
        zi.external_attr = 0o644 << 16
        zout.writestr(zi, data)
    for name, data in mods.items():
        if name not in written:  # 理论上不存在
            zi = zipfile.ZipInfo(name, date_time=(2026, 12, 22, 0, 0, 0))
            zi.compress_type = zipfile.ZIP_DEFLATED
            zout.writestr(zi, data)
    zout.close()

    print("底包:", src_ipa, "->", out_ipa, "(%.1f MB)" % (os.path.getsize(out_ipa) / 1048576.0))
    print("徽章合并：基线 %d 条（%d 组）" % (len(base_filters) - len(added_rules), len(base_groups) - len(added_groups)))
    print("  新增规则 %d 条、新图标 %d 个、新分组 %d 个（跳过重复/无图标 %d 条）" % (len(added_rules), len(new_icon_files), len(added_groups), skipped))
    for title, n in stats.items():
        print("   - %-14s +%d" % (title, n))
    print("  合并后 %d 条规则、%d 个分组、名称为 %s" % (len(pack["filters"]), len(pack["groups"]), pack["name"]))
    print("  新增规则示例:", ", ".join("%s:%s" % (a, c) for a, b, c in added_rules[:12]))
    print("应用图标: 新增 assets/app_icons/arcane.webp + icons.json 条目 Arcane")
    print("AssetManifest: 新增 %d 个资源，总计 %d 个" % (len(added_assets), len(manifest)))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

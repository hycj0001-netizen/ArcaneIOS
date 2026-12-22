#!/usr/bin/env python3
"""以 BieCuiLe-1.2.0-ios.ipa 为底包生成 cjplay 改包（cjplay-<version>.ipa）。

用法:
    python Scripts/cjplay_mod.py <BieCuiLe-1.2.0-ios.ipa> <ArcaneIOS目录> <输出.ipa> [版本号]

做四件事：
  1. 品牌/版本：CFBundleIdentifier = com.cjplay.app（含 .cjplay.）、显示名/名称 = cjplay、
     版本 1.0.0（Build 100）、推送 URL 名 com.cjplay.push（scheme 新增 cjplay 并保留旧 scheme 兼容）、
     备份 UTI 改 com.cjplay.backup、文档类型名 cjplay 源文件；应用内资源 icons.json 的 BieCuiLe 分组改名 cjplay、
     原 biecuile 图标显示名改「cjplay 原版」；内置 source_authoring.md 中 BieCuiLe 改 cjplay。
  2. 徽章：把 ArcaneIOS 的 Gold / Elite / Glow Bar / VoidXO Tinted 四套离线徽章包按 id/名称/正则
     去重后并入 assets/badges/obsidian/pack.json（包名 Obsidian + cjplay，新规则 id 前缀 cjplay-，
     新图标 cjplay_<包>_<id>.<ext>），新增图标全部注册进 AssetManifest.bin。
  3. 新增 cjplay 应用图标选项：assets/app_icons/cjplay.webp（192×192，取 ArcaneIOS 的 1024 图标），
     icons.json 追加 {id: cjplay, name: cjplay, group: cjplay}。
  4. 不改动：Flutter AOT 二进制（Runner / App.framework/App）、所有运行时 framework、界面逻辑；
     成品未签名，需自行重签安装。
"""
import json
import os
import plistlib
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
SOURCE_DOC = FA + "assets/ai/source_authoring.md"

DISPLAY_NAME = "cjplay"
BUNDLE_ID = "com.cjplay.app"
URL_NAME = "com.cjplay.push"
BACKUP_UTI = "com.cjplay.backup"
APP_ICON_ID = "cjplay"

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


def build_plist(raw: bytes, version: str) -> bytes:
    pl = plistlib.loads(raw)
    pl["CFBundleIdentifier"] = BUNDLE_ID
    pl["CFBundleDisplayName"] = DISPLAY_NAME
    pl["CFBundleName"] = DISPLAY_NAME
    pl["CFBundleShortVersionString"] = version
    pl["CFBundleVersion"] = "100" if version == "1.0.0" else version.replace(".", "")
    # URL scheme：新增 cjplay，同时保留旧 scheme 以兼容应用内可能写死的回调
    url_types = pl.get("CFBundleURLTypes") or []
    for item in url_types:
        item["CFBundleURLName"] = URL_NAME
        schemes = list(item.get("CFBundleURLSchemes") or [])
        if "cjplay" not in schemes:
            schemes.insert(0, "cjplay")
        if "biecuile" not in schemes:
            schemes.append("biecuile")
        item["CFBundleURLSchemes"] = schemes
    pl["CFBundleURLTypes"] = url_types
    # 文档类型 / 备份 UTI
    docs = pl.get("CFBundleDocumentTypes") or []
    for item in docs:
        if "CFBundleTypeName" in item:
            item["CFBundleTypeName"] = "cjplay 源文件"
        cts = item.get("LSItemContentTypes") or []
        item["LSItemContentTypes"] = [BACKUP_UTI if c == "com.langhuan.tv.backup" else c for c in cts]
    pl["CFBundleDocumentTypes"] = docs
    utis = pl.get("UTExportedTypeDeclarations") or []
    for item in utis:
        if item.get("UTTypeIdentifier") == "com.langhuan.tv.backup":
            item["UTTypeIdentifier"] = BACKUP_UTI
            item["UTTypeDescription"] = DISPLAY_NAME + " 备份"
    pl["UTExportedTypeDeclarations"] = utis
    return plistlib.dumps(pl, fmt=plistlib.FMT_BINARY, sort_keys=False)


def main() -> int:
    if len(sys.argv) < 4:
        print(__doc__)
        return 2
    src_ipa, arcane_dir, out_ipa = sys.argv[1], sys.argv[2], sys.argv[3]
    version = sys.argv[4] if len(sys.argv) > 4 else "1.0.0"
    badge_root = os.path.join(arcane_dir, "Resources", "badge-builtin")
    icon_map = json.load(open(os.path.join(badge_root, "icon-map.json"), encoding="utf-8"))
    zin = zipfile.ZipFile(src_ipa)

    # ---------- 1. 合并徽章 ----------
    pack = json.loads(zin.read(PACK_PATH).decode("utf-8"))
    base_filters = pack["filters"]
    base_groups = pack["groups"]
    existing_ids = {r["id"] for r in base_filters}
    existing_names = {norm(r["name"]) for r in base_filters}
    existing_pairs = {(norm(r["name"]), r.get("pattern")) for r in base_filters}
    group_ids = {g["id"] for g in base_groups}
    new_icon_files = {}
    added_rules, added_groups = [], []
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
            icon_path = os.path.join(badge_root, icon_rel) if icon_rel else None
            if not icon_path or not os.path.isfile(icon_path):
                skipped += 1
                continue
            data = open(icon_path, "rb").read()
            ext = sniff_ext(data, os.path.splitext(icon_rel)[1] or ".webp")
            fname = "cjplay_%s_%s%s" % (short, safe_id(r["id"]), ext)
            new_icon_files["assets/badges/obsidian/" + fname] = data
            gid = r.get("groupId")
            if gid and gid not in group_ids and gid in gmap:
                pack["groups"].append(dict(gmap[gid]))
                group_ids.add(gid)
                added_groups.append(gid)
            new_id = "cjplay-%s-%s" % (short, r["id"])
            i = 2
            while new_id in existing_ids:
                new_id = "cjplay-%s-%s-%d" % (short, r["id"], i)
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
    pack["name"] = "Obsidian + " + DISPLAY_NAME
    pack_bytes = json.dumps(pack, ensure_ascii=False, separators=(",", ":")).encode("utf-8")

    # ---------- 2. cjplay 应用图标 + 品牌化 icons.json ----------
    from PIL import Image
    src_icon = os.path.join(arcane_dir, "Resources", "Assets.xcassets", "AppIcon.appiconset", "icon-1024.png")
    tmp_icon = os.path.join(os.path.dirname(os.path.abspath(out_ipa)), "_cjplay_app_icon.webp")
    Image.open(src_icon).convert("RGBA").resize((192, 192), Image.LANCZOS).save(tmp_icon, "WEBP", quality=92)
    cjplay_icon_bytes = open(tmp_icon, "rb").read()
    os.remove(tmp_icon)

    icons_json = json.loads(zin.read(ICONS_JSON).decode("utf-8"))
    icons = icons_json.setdefault("icons", [])
    for it in icons:
        if it.get("group") == "BieCuiLe":
            it["group"] = DISPLAY_NAME
        if it.get("id") == "biecuile" and it.get("name") == "biecuile":
            it["name"] = DISPLAY_NAME + "（原版）"
    if not any(i.get("id") == APP_ICON_ID for i in icons):
        icons.append({"id": APP_ICON_ID, "name": DISPLAY_NAME, "group": DISPLAY_NAME})
    icons_bytes = json.dumps(icons_json, ensure_ascii=False, indent=1).encode("utf-8")

    # ---------- 3. 内置文档品牌化 ----------
    try:
        doc = zin.read(SOURCE_DOC).decode("utf-8")
        doc = doc.replace("BieCuiLe", DISPLAY_NAME)
        source_doc_bytes = doc.encode("utf-8")
    except KeyError:
        source_doc_bytes = None

    # ---------- 4. Info.plist ----------
    plist_bytes = build_plist(zin.read(APP_PREFIX + "Info.plist"), version)

    # ---------- 5. AssetManifest ----------
    manifest = manifest_codec.loads(zin.read(MANIFEST_PATH))
    added_assets = []
    for rel in list(new_icon_files.keys()) + ["assets/app_icons/" + APP_ICON_ID + ".webp"]:
        if rel not in manifest:
            manifest[rel] = [{"asset": rel}]
            added_assets.append(rel)
    manifest_bytes = manifest_codec.dumps(manifest)

    # ---------- 6. 写新 IPA ----------
    mods = {
        PACK_PATH: pack_bytes,
        MANIFEST_PATH: manifest_bytes,
        ICONS_JSON: icons_bytes,
        APP_PREFIX + "Info.plist": plist_bytes,
    }
    if source_doc_bytes is not None:
        mods[SOURCE_DOC] = source_doc_bytes
    adds = {FA + "assets/app_icons/" + APP_ICON_ID + ".webp": cjplay_icon_bytes}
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
        data = mods.get(name) if name in mods else zin.read(name)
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
    zout.close()

    print("底包:", src_ipa, "->", out_ipa, "版本", version, "(%.1f MB)" % (os.path.getsize(out_ipa) / 1048576.0))
    print("包名:", BUNDLE_ID, "| 显示名/名称:", DISPLAY_NAME, "| 版本:", version, "/ 100")
    print("徽章：基线 %d 条，新增 %d 条、图标 %d 个、分组 %d 个（跳过重复 %d 条）" % (
        len(base_filters) - len(added_rules), len(added_rules), len(new_icon_files), len(added_groups), skipped))
    for title, n in stats.items():
        print("   - %-14s +%d" % (title, n))
    print("  合并后 %d 条 / %d 组，包名 %s" % (len(pack["filters"]), len(pack["groups"]), pack["name"]))
    print("图标选项：新增 assets/app_icons/%s.webp（192×192 webp），icons.json 分组 BieCuiLe → %s" % (APP_ICON_ID, DISPLAY_NAME))
    print("AssetManifest：新增 %d 项，共 %d 项" % (len(added_assets), len(manifest)))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

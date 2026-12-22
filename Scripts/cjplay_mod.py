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
  4. Dart AOT 等长文本补丁：版本行/可见文案 BieCuiLe → cjplay，QQ 群联系方式/群号/加群 URL/提示置空。
  5. 默认桌面图标：若存在 ModAssets/Assets.car（CI 用 macOS actool 由 Resources/ModAssets.xcassets 编译，
     见 .github/workflows/cjplay-assets.yml），替换 IPA 根目录 Assets.car —— AppIcon 为 cjplay 图标，
     LaunchImage 为白底占位。原始 BieCuiLe 启动图不再存在于 car 中。
  6. 不改动：Runner、其他运行时 framework、界面逻辑；成品未签名，需自行重签安装。
"""
import json
import os
import plistlib
import re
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
APP_BIN = APP_PREFIX + "Frameworks/App.framework/App"
ASSETS_CAR = APP_PREFIX + "Assets.car"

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


def patch_aot(app: bytes):
    """Dart AOT 快照等长字符串补丁（只改显示文案/无效化跳转，不改对象长度，不移动任何偏移）。

    - 版本行前缀：独立 ASCII 串 "BieCuiLe"（8）→ "cjplay. "（8），"BieCuiLe "（9）→ "cjplay.  "（9）；
    - UTF-16 显示文本内 "BieCuiLe"（8 码元）→ "cjplay  "（8 码元）；
    - 去掉 QQ 群联系方式：两处副标题、群号 "1081010521"、加群跳转 URL、失败提示，全部替换为等长空格。
    UA / 加密盐 / 文件名等参与逻辑的旧名常量保持原样。
    """
    buf = bytearray(app)
    report = []

    def span(start: int, old: bytes, new: bytes, kind: str):
        assert len(old) == len(new), (kind, len(old), len(new))
        assert buf[start:start + len(old)] == old, (kind, start)
        buf[start:start + len(old)] = new
        report.append((kind, start, len(old), old, new))

    # 1) UTF-16 文案中的 BieCuiLe（协议、诊断、HTML 页面标题等显示文本）
    old16 = "BieCuiLe".encode("utf-16-le")
    new16 = "cjplay  ".encode("utf-16-le")
    for m in re.finditer(re.escape(old16), app):
        span(m.start(), old16, new16, "utf16-brand")

    # 2) 独立 ASCII 品牌常量（版本行/关于页用；逻辑串如 UA、加密盐、文件名不动）
    for m in re.finditer(rb"BieCuiLe", app):
        p = m.start()
        prev = app[p - 1] if p > 0 else 0
        nxt = app[p + 8] if p + 8 < len(app) else 0
        if not (32 <= prev <= 126) and not (32 <= nxt <= 126):
            span(p, b"BieCuiLe", b"cjplay. ", "ascii-brand")
    for m in re.finditer(rb"BieCuiLe ", app):
        p = m.start()
        prev = app[p - 1] if p > 0 else 0
        nxt = app[p + 9] if p + 9 < len(app) else 0
        if not (32 <= prev <= 126) and not (32 <= nxt <= 126):
            span(p, b"BieCuiLe ", b"cjplay.  ", "ascii-brand-space")

    # 3) QQ 群联系方式：文案、群号、跳转 URL、提示语全部变等长空格
    phrases = [
        "QQ 群 1081010521 · 点击加群，长按复制群号",
        "QQ 群 · 点击加群，长按复制群号",
        "没能打开加群页面，群号已复制",
    ]
    for phrase in phrases:
        old = phrase.encode("utf-16-le")
        new = (" " * len(phrase)).encode("utf-16-le")
        for m in re.finditer(re.escape(old), app):
            span(m.start(), old, new, "qq-text")
    for m in re.finditer(rb"1081010521", app):
        span(m.start(), b"1081010521", b" " * 10, "qq-number")
    url_re = re.compile(rb"https://qun\.qq\.com/[A-Za-z0-9\-._~:/?#\[\]@!$&'()*+,;=%]+")
    for m in url_re.finditer(app):
        span(m.start(), m.group(0), b" " * len(m.group(0)), "qq-url")

    return bytes(buf), report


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

    # ---------- 2b. cjplay 主题图标变体（4 个 192×192 webp，同为 cjplay 分组） ----------
    from PIL import ImageDraw, ImageFilter
    base_icon = Image.open(src_icon).convert("RGBA")
    work_dir = os.path.dirname(os.path.abspath(out_ipa))

    def _rounded_icon(size):
        glyph = base_icon.resize((size, size), Image.LANCZOS)
        mask = Image.new("L", (size, size), 0)
        ImageDraw.Draw(mask).rounded_rectangle((0, 0, size - 1, size - 1), radius=int(round(size * 0.2237)), fill=255)
        glyph.putalpha(mask)
        return glyph

    def _gradient_bg(c1, c2):
        g = Image.new("RGB", (192, 192))
        px = g.load()
        for y in range(192):
            for x in range(192):
                t = (x + y) / 382.0
                px[x, y] = tuple(int(c1[i] * (1 - t) + c2[i] * t) for i in range(3))
        return g.convert("RGBA")

    def _variant_icon(c1, c2, glow=None):
        canvas = _gradient_bg(c1, c2)
        glyph = _rounded_icon(136)
        if glow is not None:
            outline = Image.new("L", (192, 192), 0)
            outline.paste(glyph.split()[3], (28, 28))
            outline = outline.filter(ImageFilter.GaussianBlur(9))
            tinted = Image.new("RGBA", (192, 192), glow + (0,))
            tinted.putalpha(outline.point(lambda v: int(v * 0.75)))
            canvas.alpha_composite(tinted)
        canvas.alpha_composite(glyph, (28, 28))
        return canvas.convert("RGB")

    variant_specs = [
        ("cjplay_dark", "cjplay 暗夜", (10, 14, 28), (27, 38, 66), None),
        ("cjplay_gold", "cjplay 金色", (22, 16, 8), (70, 50, 18), None),
        ("cjplay_blue", "cjplay 蓝紫", (43, 108, 246), (156, 107, 255), None),
        ("cjplay_glow", "cjplay 霓光", (7, 7, 11), (22, 14, 44), (150, 110, 255)),
    ]
    variant_bytes = {}
    for vid, vname, c1, c2, glow in variant_specs:
        tmp_var = os.path.join(work_dir, "_cjplay_%s.webp" % vid)
        _variant_icon(c1, c2, glow).save(tmp_var, "WEBP", quality=92)
        variant_bytes["assets/app_icons/%s.webp" % vid] = open(tmp_var, "rb").read()
        os.remove(tmp_var)
        if not any(i.get("id") == vid for i in icons):
            icons.append({"id": vid, "name": vname, "group": DISPLAY_NAME})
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
    for rel in list(new_icon_files.keys()) + ["assets/app_icons/" + APP_ICON_ID + ".webp"] + list(variant_bytes.keys()):
        if rel not in manifest:
            manifest[rel] = [{"asset": rel}]
            added_assets.append(rel)
    manifest_bytes = manifest_codec.dumps(manifest)

    # ---------- 5.5 Dart AOT 等长文本补丁 ----------
    original_app = zin.read(APP_BIN)
    patched_app, patch_report = patch_aot(original_app)
    assert len(patched_app) == len(original_app)
    kinds = {}
    for kind, *_ in patch_report:
        kinds[kind] = kinds.get(kind, 0) + 1

    # ---------- 5.6 默认桌面图标：替换 Assets.car（由 macOS actool 在 CI 编译） ----------
    car_path = os.path.join(arcane_dir, "ModAssets", "Assets.car")
    car_bytes = None
    if os.path.isfile(car_path):
        car_bytes = open(car_path, "rb").read()
        assert car_bytes[:8] == b"BOMStore", "ModAssets/Assets.car 不是有效的 BOMStore car"

    # ---------- 6. 写新 IPA ----------
    mods = {
        PACK_PATH: pack_bytes,
        MANIFEST_PATH: manifest_bytes,
        ICONS_JSON: icons_bytes,
        APP_PREFIX + "Info.plist": plist_bytes,
        APP_BIN: patched_app,
    }
    if car_bytes is not None:
        mods[ASSETS_CAR] = car_bytes

    # 根目录 loose 图标（老式/通知/设置位）：同步换成 cjplay 图标，和 Assets.car 保持一致
    loose_changed = []
    icon_source = Image.open(src_icon).convert("RGB")
    for name, px in (("AppIcon60x60@2x.png", 120), ("AppIcon76x76@2x~ipad.png", 152)):
        key = APP_PREFIX + name
        if key in zin.namelist():
            tmp_loose = os.path.join(os.path.dirname(os.path.abspath(out_ipa)), "_cjplay_loose_%d.png" % px)
            icon_source.resize((px, px), Image.LANCZOS).save(tmp_loose, "PNG")
            mods[key] = open(tmp_loose, "rb").read()
            os.remove(tmp_loose)
            loose_changed.append(name)
    if source_doc_bytes is not None:
        mods[SOURCE_DOC] = source_doc_bytes
    adds = {FA + "assets/app_icons/" + APP_ICON_ID + ".webp": cjplay_icon_bytes}
    for rel, data in variant_bytes.items():
        adds[FA + rel] = data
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
    print("图标选项：新增 assets/app_icons/%s.webp + cjplay 主题变体 %s（192×192 webp），icons.json 分组 BieCuiLe → %s" % (
        APP_ICON_ID, ", ".join(v[0] for v in variant_specs), DISPLAY_NAME))
    print("AssetManifest：新增 %d 项，共 %d 项" % (len(added_assets), len(manifest)))
    if car_bytes is not None:
        print("默认桌面图标：替换 Assets.car（%d → %d 字节；AppIcon=cjplay 图标，LaunchImage=cjplay 品牌启动图）" % (
            len(zin.read(ASSETS_CAR)), len(car_bytes)))
    else:
        print("默认桌面图标：未找到 ModAssets/Assets.car，保持 BieCuiLe 原图标")
    print("根目录 loose 图标：替换 %s" % (", ".join(loose_changed) if loose_changed else "（原包没有对应文件）"))
    print("Dart AOT 等长补丁：%d 处（长度不变）%s" % (len(patch_report), kinds))
    for kind in ("ascii-brand", "ascii-brand-space", "utf16-brand", "qq-text", "qq-number", "qq-url"):
        items = [r for r in patch_report if r[0] == kind]
        if not items:
            continue
        if kind == "qq-url":
            print("   - %-18s %d 处（URL 长 %d 字节 → 等长空格）" % (kind, len(items), items[0][2]))
        elif kind == "qq-number":
            print("   - %-18s %d 处（群号 → 等长空格）" % (kind, len(items)))
        elif kind == "qq-text":
            print("   - %-18s %d 处（%r → 等长空格）" % (kind, len(items), items[0][3].decode("utf-16-le")[:26]))
        elif kind == "ascii-brand":
            print("   - %-18s %d 处（%r → %r）" % (kind, len(items), items[0][3].decode(), items[0][4].decode()))
        elif kind == "ascii-brand-space":
            print("   - %-18s %d 处（%r → %r）" % (kind, len(items), items[0][3].decode(), items[0][4].decode()))
        else:
            print("   - %-18s %d 处（UTF-16 显示文本 BieCuiLe → cjplay  ）" % (kind, len(items)))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

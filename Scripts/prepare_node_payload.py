#!/usr/bin/env python3
"""把 Arcane APK 里的 Node 宿主资产还原成 Resources/nodejs-project/（M3 nodejs-mobile 用）。

用法:
    python Scripts/prepare_node_payload.py <Arcane APK 路径> [输出目录]

做的事:
  1. 展开 assets/node/payload.json 的 12 个脚本到 nodejs-project/（保持相对路径）
  2. 复制 assets/node/tvbox_js/lib/* 到 nodejs-project/tvbox_js/lib/
  3. 复制 licenses 与 PROVENANCE.json
  4. 写出入口 main.js（require('./host.js')）
  5. 用 PROVENANCE.json 的 sha256 校验还原出来的脚本
"""
import hashlib
import json
import os
import sys
import zipfile


def sha256_text(text: str) -> str:
    return hashlib.sha256(text.encode("utf-8")).hexdigest()


def write_text(path: str, text: str) -> None:
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        f.write(text)


def main() -> int:
    if len(sys.argv) < 2:
        print(__doc__)
        return 2
    apk = sys.argv[1]
    here = os.path.dirname(os.path.abspath(__file__))
    out = sys.argv[2] if len(sys.argv) > 2 else os.path.normpath(os.path.join(here, "..", "Resources", "nodejs-project"))

    z = zipfile.ZipFile(apk)
    payload = json.loads(z.read("assets/node/payload.json").decode("utf-8"))
    prov = json.loads(z.read("assets/node/PROVENANCE.json").decode("utf-8"))

    # 1. 脚本
    for rel, content in payload.items():
        write_text(os.path.join(out, rel), content)

    # 2. tvbox_js/lib
    lib_count = 0
    for name in z.namelist():
        if name.startswith("assets/node/tvbox_js/lib/") and not name.endswith("/"):
            rel = name[len("assets/node/"):]
            data = z.read(name)
            target = os.path.join(out, rel)
            os.makedirs(os.path.dirname(target), exist_ok=True)
            with open(target, "wb") as f:
                f.write(data)
            lib_count += 1

    # 2.5 内置 JS 引擎引导包（APK assets/js-bootstrap → nodejs-project/engine/）。
    # mac-host.js 启动时要求 engine/index.js + index.config.js；这份引导包只发布 host 就绪，
    # 真正的 TVBox JS 爬虫仍由 mac-host 拉起的 tvbox_js/host.js 在 worker 里运行。
    engine_count = 0
    for name in z.namelist():
        if name.startswith("assets/js-bootstrap/") and not name.endswith("/"):
            rel = name[len("assets/js-bootstrap/"):]
            if "/" in rel or not rel.endswith(".js"):
                continue
            target = os.path.join(out, "engine", rel)
            os.makedirs(os.path.dirname(target), exist_ok=True)
            with open(target, "wb") as f:
                f.write(z.read(name))
            engine_count += 1

    # 3. 许可证 / 来源 / 入口
    for name in [
        "assets/node/LICENSE.mobile.txt",
        "assets/node/LICENSE.node.txt",
        "assets/node/hls-adblock-Apache-2.0.txt",
        "assets/node/hls-adblock-GPL-3.0.txt",
        "assets/node/hls-adblock-NOTICE.txt",
        "assets/node/PROVENANCE.json",
    ]:
        if name in z.namelist():
            target = os.path.join(out, "licenses", os.path.basename(name))
            os.makedirs(os.path.dirname(target), exist_ok=True)
            with open(target, "wb") as f:
                f.write(z.read(name))

    # 入口：等价于桌面端 `node host.js <packageDir>`。
    # iOS 宿主通过 node_start 传入 argv = ["node", "<...>/main.js", "<packageDir>"]。
    write_text(
        os.path.join(out, "main.js"),
        "'use strict';\n// Entry for nodejs-mobile: argv[2] must be the engine package directory\n// (containing index.js + index.config.js), same as `node host.js <packageDir>`.\nrequire('./host.js');\n",
    )

    # 4. 校验
    bad = []
    checked = 0
    for rel, expected in prov.get("files", {}).items():
        if rel not in payload:
            continue
        checked += 1
        if sha256_text(payload[rel]) != expected:
            bad.append(rel)

    total = 0
    for root, _, files in os.walk(out):
        for fn in files:
            total += os.path.getsize(os.path.join(root, fn))

    print(f"输出目录: {out}")
    print(f"脚本 {len(payload)} 个，tvbox_js/lib {lib_count} 个，engine 引导 {engine_count} 个，合计 {total/1024:.0f} KB")
    print(f"PROVENANCE sha256 校验: {checked - len(bad)}/{checked} 通过")
    if bad:
        print("校验失败:", ", ".join(bad))
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

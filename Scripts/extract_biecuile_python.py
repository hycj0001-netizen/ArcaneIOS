#!/usr/bin/env python3
"""从 BieCuiLe-1.2.0-ios.ipa 提取嵌入式 Python 3.13 运行时（serious_python 资产）到本工程。

用法:
    python Scripts/extract_biecuile_python.py <BieCuiLe-1.2.0-ios.ipa> [输出目录]

提取内容（输出目录默认 ArcaneIOS/PythonRuntime）:
  1. python.bundle/           stdlib（pyc）、site-packages（requests/lxml/bs4/pyquery/Crypto 等）、app（runner.py、base/）
  2. Frameworks/Python.framework
  3. Frameworks/<每个 .fwork 引用的扩展模块>.framework（约 106 个）
不包含 Dart 专用桥（dart_bridge）与 Flutter 框架；本工程用 Swift/ObjC 直接驱动 CPython。
"""
import os
import re
import shutil
import sys
import zipfile

APP = "Payload/Runner.app/"
PB = APP + "python.bundle/"
FW = APP + "Frameworks/"


def copy_prefix(z, names, prefix, out_root):
    count = 0
    for n in names:
        if not n.startswith(prefix) or n.endswith("/"):
            continue
        rel = n[len(prefix):]
        dst = os.path.join(out_root, rel)
        os.makedirs(os.path.dirname(dst), exist_ok=True)
        with open(dst, "wb") as f:
            f.write(z.read(n))
        count += 1
    return count


def main() -> int:
    if len(sys.argv) < 2:
        print(__doc__)
        return 2
    ipa = sys.argv[1]
    here = os.path.dirname(os.path.abspath(__file__))
    out = sys.argv[2] if len(sys.argv) > 2 else os.path.normpath(os.path.join(here, "..", "PythonRuntime"))
    z = zipfile.ZipFile(ipa)
    names = z.namelist()

    if os.path.exists(out):
        shutil.rmtree(out)
    os.makedirs(out)

    # 1. python.bundle
    pb_count = copy_prefix(z, names, PB, os.path.join(out, "python.bundle"))

    # 2. .fwork → 扩展模块 framework 名
    needed = set()
    for n in names:
        if n.startswith(PB) and n.endswith(".fwork"):
            t = z.read(n).decode("utf-8", "replace").strip()
            m = re.match(r"Frameworks/(.+)\.framework/", t)
            if m:
                needed.add(m.group(1))

    # 3. 复制 Python.framework 与扩展 frameworks
    fw_root = os.path.join(out, "Frameworks")
    os.makedirs(fw_root)
    copied = 0
    missing = []
    total = 0
    for fw in sorted(needed | {"Python"}):
        prefix = FW + fw + ".framework/"
        files = [n for n in names if n.startswith(prefix) and not n.endswith("/")]
        if not files:
            missing.append(fw)
            continue
        for n in files:
            rel = n[len(prefix):]
            dst = os.path.join(fw_root, fw + ".framework", rel)
            os.makedirs(os.path.dirname(dst), exist_ok=True)
            with open(dst, "wb") as f:
                f.write(z.read(n))
            total += z.getinfo(n).file_size
        copied += 1

    print("python.bundle 文件:", pb_count)
    print("framework 复制:", copied, "（其中扩展", len(needed), "个）", "缺失:", missing)
    print("framework 总大小: %.1f MB" % (total / 1048576.0))
    if missing:
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

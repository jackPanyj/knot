#!/usr/bin/env python3
"""把代码里的界面字符串同步进 Knot/Localizable.xcstrings。

用法：先 scripts/build.sh（编译器会把 Text("…")、String(localized: "…") 提取成 .stringsdata），再
    python3 scripts/sync-strings.py [补充翻译.json]
- 新出现的 key 加进来；代码里已经没有的 key 删掉；已有的英文翻译保留。
- 可选参数是 {中文: 英文} 的 JSON，用来批量补翻译。
- 还缺英文的 key 会列出来，退出码 1（测试 LocalizationCoverageTests 也会拦）。
"""
import glob
import json
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CATALOG = os.path.join(ROOT, "Knot", "Localizable.xcstrings")
HAN = re.compile(r"[一-鿿]")

keys = {}
for f in glob.glob(os.path.join(ROOT, "build/Build/Intermediates.noindex/Knot.build/*/Knot.build/Objects-normal/*/*.stringsdata")):
    d = json.load(open(f))
    for e in d.get("tables", {}).get("Localizable", []):
        if HAN.search(e["key"]):
            keys[e["key"]] = True
if not keys:
    sys.exit("没找到 .stringsdata，先跑 scripts/build.sh")

cat = json.load(open(CATALOG))
old = cat.get("strings", {})
extra = json.load(open(sys.argv[1])) if len(sys.argv) > 1 else {}

strings, missing = {}, []
for k in sorted(keys):
    old_en = old.get(k, {}).get("localizations", {}).get("en", {})
    en = extra.get(k) or old_en.get("stringUnit", {}).get("value")
    # 中文也显式写一份：开发语言是英文（别的语言回落英文），没有中文表的话中文系统也会显示英文
    loc = {"zh-Hans": {"stringUnit": {"state": "translated", "value": k}}}
    if en:
        loc["en"] = {"stringUnit": {"state": "translated", "value": en}}
    elif "variations" in old_en:
        # 单复数等变体（1 Account / 3 Accounts）是手工配的，原样保留
        loc["en"] = old_en
    else:
        missing.append(k)
    strings[k] = {"localizations": loc}

cat["strings"] = strings
with open(CATALOG, "w") as f:
    json.dump(cat, f, ensure_ascii=False, indent=2, sort_keys=True)
    f.write("\n")
print("共 {} 个字符串，删掉 {} 个旧的".format(len(strings), len(set(old) - set(strings))))
if missing:
    print("还缺英文：")
    for k in missing:
        print("  " + k)
    sys.exit(1)

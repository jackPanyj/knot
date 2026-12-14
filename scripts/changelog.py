#!/usr/bin/env python3
"""CHANGELOG.md 的两个操作（给 scripts/release.sh 用）。

  python3 scripts/changelog.py notes              打印「未发布」里有内容的部分（作为 Release 说明）；没内容就报错退出
  python3 scripts/changelog.py release 0.2.4 2026-12-15   把「未发布」改成「0.2.4 · 日期」，上面放一个新的空「未发布」
"""
import re, sys
from pathlib import Path

PATH = Path(__file__).resolve().parent.parent / "CHANGELOG.md"
UNRELEASED = "## 未发布 · Unreleased"
TEMPLATE = UNRELEASED + "\n\n### 新功能 · New\n\n### 改进 · Improved\n\n### 修复 · Fixed\n"


def split(text):
    """返回 (「未发布」之前, 「未发布」正文, 之后从下一个 ## 开始)"""
    i = text.index(UNRELEASED)
    body_start = i + len(UNRELEASED)
    m = re.search(r"^## ", text[body_start:], re.M)
    end = body_start + m.start() if m else len(text)
    return text[:i], text[body_start:end], text[end:]


def compact(body):
    """去掉没有条目的 ### 小节，返回整理后的正文（可能为空）"""
    out, group = [], []
    def flush():
        if any(l.startswith("- ") for l in group):
            out.extend(group)
    for line in body.strip().splitlines():
        if line.startswith("### "):
            flush()
            group = [line]
        elif line.strip() or group:
            group.append(line)
    flush()
    return "\n".join(l for l in out).strip()


def main():
    text = PATH.read_text()
    if len(sys.argv) >= 2 and sys.argv[1] == "notes":
        notes = compact(split(text)[1])
        if not notes:
            sys.exit("CHANGELOG.md 的「未发布」里还没有内容，先写上这一版改了什么")
        print(notes)
    elif len(sys.argv) == 4 and sys.argv[1] == "release":
        version, date = sys.argv[2], sys.argv[3]
        head, body, rest = split(text)
        notes = compact(body)
        if not notes:
            sys.exit("CHANGELOG.md 的「未发布」里还没有内容")
        PATH.write_text(head + TEMPLATE + "\n" + f"## {version} · {date}\n\n" + notes + "\n\n" + rest.lstrip("\n"))
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main()

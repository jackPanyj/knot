#!/usr/bin/env python3
"""今天 / 本周 / 本月 / 今年过去了多少：进度条行（rows）的例子，不联网。

KNOT_NOW 可以指定时间（测试用），格式 2026-12-14T12:00:00。
"""
import calendar
import json
import os
from datetime import datetime, timedelta

now = datetime.fromisoformat(os.environ["KNOT_NOW"]) if os.environ.get("KNOT_NOW") else datetime.now()
today = now.replace(hour=0, minute=0, second=0, microsecond=0)


def frac(start, length):
    return min(max((now - start) / length, 0.0), 1.0)


week_start = today - timedelta(days=today.weekday())          # 周一开始
month_start = today.replace(day=1)
month_days = calendar.monthrange(now.year, now.month)[1]
year_start = today.replace(month=1, day=1)
year_days = 366 if calendar.isleap(now.year) else 365

parts = [
    ("今天", frac(today, timedelta(days=1)), "orange"),
    ("本周", frac(week_start, timedelta(days=7)), "teal"),
    ("本月", frac(month_start, timedelta(days=month_days)), "blue"),
    ("今年", frac(year_start, timedelta(days=year_days)), "purple"),
]

print(json.dumps({
    "title": "时间进度",
    "icon": "hourglass",
    "tint": "purple",
    "pages": [{
        "value": "今年 {}%".format(round(parts[3][1] * 100)),
        "rows": [{"label": name, "value": "{}%".format(round(f * 100)), "progress": f, "tint": tint}
                 for name, f, tint in parts],
    }],
}, ensure_ascii=False))

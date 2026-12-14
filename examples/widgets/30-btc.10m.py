#!/usr/bin/env python3
"""BTC 价格：大数字 + 14 天折线 + 详情页的例子。数据来自 CoinGecko 免费接口，不用 key。

KNOT_BTC_RESPONSE 可以指定一个 JSON 文件代替联网（测试用）。
出错时往 stderr 打一行原因再退出，卡片会显示这行字。
"""
import json
import os
import sys
import urllib.request
from datetime import datetime

URL = "https://api.coingecko.com/api/v3/coins/bitcoin/market_chart?vs_currency=usd&days=14"


def fail(msg):
    print(msg, file=sys.stderr)
    sys.exit(1)


def load():
    path = os.environ.get("KNOT_BTC_RESPONSE")
    if path:
        with open(path) as f:
            return json.load(f)
    req = urllib.request.Request(URL, headers={"User-Agent": "knot-widget"})
    try:
        with urllib.request.urlopen(req, timeout=15) as r:
            return json.load(r)
    except Exception as e:  # 网络不通、超时、限流
        fail("CoinGecko：{}".format(e))


data = load()
if "prices" not in data:
    fail("CoinGecko：{}".format((data.get("status") or {}).get("error_message") or data))

# 每天取最后一个价（按本机时区分天）
by_day = {}
for ms, price in data["prices"]:
    by_day[datetime.fromtimestamp(ms / 1000).strftime("%Y-%m-%d")] = price
days = sorted(by_day)[-14:]
if not days:
    fail("CoinGecko：没有数据")


def usd(v):
    return "${:,.0f}".format(v)


last = by_day[days[-1]]
prev = by_day[days[-2]] if len(days) > 1 else None
change = "较昨天 {:+.1f}%".format((last - prev) / prev * 100) if prev else ""

items = []
for i, d in enumerate(reversed(days)):
    p = by_day[d]
    before = by_day[days[-i - 2]] if i + 1 < len(days) else None
    item = {"title": d[5:], "value": usd(p),
            "stats": [{"title": "收盘价", "value": usd(p)}]}
    if before:
        pct = (p - before) / before * 100
        item["tint"] = "green" if pct >= 0 else "red"
        item["stats"].append({"title": "涨跌", "value": "{:+.1f}%".format(pct)})
    if i == 0:
        item["badge"] = "最新"
    items.append(item)

print(json.dumps({
    "title": "BTC",
    "icon": "bitcoinsign.circle.fill",
    "tint": "orange",
    "pages": [
        {"title": "BTC", "value": "USD", "stat": {"text": usd(last), "subtitle": change}},
        {"title": "BTC 走势", "value": usd(last),
         "chart": {"points": [{"label": d, "value": by_day[d], "display": usd(by_day[d])} for d in days], "unit": "$"}},
    ],
    "detail": {"items": items},
}, ensure_ascii=False))

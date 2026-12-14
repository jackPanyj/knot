# Knot 小组件插件

这个文件夹里的每个脚本就是启动器首页的一张卡片。加卡片：放一个脚本进来；删卡片：删掉脚本（或者把文件名改成以 `_` 开头，临时停用）。不用重启 App，下次打开启动器就生效。

## 文件名

`名字.刷新间隔.扩展名`，例如 `10-hello.1m.sh`、`30-btc.10m.py`。

- 刷新间隔：`10s`、`5m`、`2h`、`1d`；不写默认 5 分钟，最短 10 秒。只在启动器打开时才检查要不要刷新，平时不在后台跑。跨过零点也会重新跑一次。
- 卡片按文件名排序，想调顺序就改前面的数字。
- 以 `.` 或 `_` 开头的文件、`.md` `.json` `.txt` 文件、子文件夹都会被跳过（可以放配置和数据）。

## 怎么运行

- 有可执行权限（`chmod +x`）就直接运行，靠第一行的 `#!` 决定用什么解释器；没有的话 `.py` 用 python3、`.js` 用 node、`.rb` 用 ruby、其他用 bash。
- 工作目录是这个文件夹。PATH 里有 `/opt/homebrew/bin`、`/usr/local/bin`、`~/.bun/bin`、`~/.local/bin` 和系统目录。环境变量 `KNOT_PLUGIN_DIR` 是这个文件夹的路径。
- 25 秒没跑完就连同它起的子进程一起杀掉，卡片显示「超时」。
- 多个插件同时跑，各自有超时，谁先好谁先显示。
- 出错时：退出码不是 0，卡片会显示 stderr 的最后一行（所以报错就 `print("原因", file=sys.stderr); sys.exit(1)`）。之前成功过的话，卡片继续显示旧数据，标题旁边多一个橙色感叹号，一分钟后重试。

⚠️ 插件就是你自己的程序，Knot 不做沙盒，权限和你在终端里运行它一样。别放来路不明的脚本。

## 输出格式

往 stdout 打印一段 JSON：

```json
{
  "title": "AI 花费",
  "icon": "sparkles",
  "tint": "orange",
  "pages": [ ... ],
  "detail": { "items": [ ... ] },
  "open": "https://example.com"
}
```

| 字段 | 必填 | 说明 |
|---|---|---|
| `title` | 是 | 卡片标题，也是详情页的标题 |
| `icon` | | SF Symbols 图标名，如 `sparkles`、`chart.line.uptrend.xyaxis`、`bitcoinsign.circle.fill` |
| `tint` | | 颜色：`orange` `green` `blue` `red` `purple` `pink` `yellow` `teal` `indigo` `mint` `cyan` `gray` `brown`，或 `#RRGGBB` |
| `pages` | | 卡片的页，可以有多页（鼠标放在卡上上下滑动翻页）。只有一页时可以不写 `pages`，把 `value` / `chart` / `stat` / `rows` 直接写在顶层 |
| `detail` | | 点卡片打开的详情页（左边列表 + 右边明细） |
| `open` | | 没有 `detail` 时，点卡片打开这个网址 |

### 一页（page）

```json
{ "title": "花费", "icon": "sparkles", "tint": "orange", "value": "今 $17", "chart": { ... } }
```

- `title` / `icon` / `tint`：不写就用卡片的。
- `value`：卡片右上角的字。
- 下面三种内容选一种：

**折线图 `chart`**

```json
"chart": {
  "points": [
    { "label": "2026-12-13", "value": 143.2, "display": "$143" },
    { "label": "2026-12-14", "value": 17.2,  "display": "$17.20" }
  ],
  "average": true,
  "averageText": "$99",
  "unit": "$",
  "unitSuffix": " 人"
}
```

- `label` 写成 `yyyy-MM-dd` 时，卡片下方显示成 `12-14`，最后一天是今天就写「今天」。
- `display`：鼠标停在这个点上显示的字；不写就用数值加 `unit` / `unitSuffix`。
- `average: true` 画一条虚线：除最后一个点以外的平均值（最后一个点通常是还没过完的今天）。`averageText` 是虚线说明里的字，不写就按数值格式化。

**大数字 `stat`**

```json
"stat": { "text": "$98,231", "subtitle": "24 小时 +3.2%" }
```

**进度条行 `rows`**（卡片矮时显示 3 行，高时 6～8 行）

```json
"rows": [
  { "label": "磁盘", "value": "115G", "detail": "剩余", "progress": 0.75, "tint": "green" }
]
```

### 详情页（detail）

```json
"detail": {
  "items": [
    {
      "title": "12-14", "subtitle": "周日", "badge": "今天", "value": "$17.20", "tint": "green",
      "stats": [ { "title": "花费", "value": "$17.20", "sub": "较日均 -80%" } ],
      "table": { "columns": ["模型", "花费"], "rows": [["claude-opus", "$12.00"]] },
      "warning": "这天有数为 0",
      "note": "按 API 价估算"
    }
  ]
}
```

- 左边每一行：`tint` 小圆点、`title`、灰色的 `subtitle`、`badge` 小标签、右边的 `value`。在启动器里用 ↑↓ 切换。
- 右边：`stats` 数字格（每行最多 3 个）、红色的 `warning`、`table` 表格（第一列靠左，其他列靠右）、灰色小字 `note`。

## 最小例子

`50-hello.1m.sh`：

```sh
#!/bin/sh
echo "{\"title\":\"现在几点\",\"icon\":\"clock\",\"stat\":{\"text\":\"$(date +%H:%M)\",\"subtitle\":\"$(date +%m-%d)\"}}"
```

Knot 仓库的 `examples/widgets/` 里有三个例子，可以直接拷进这个文件夹：

- `10-hello.1m.sh`：最小的 bash 插件，显示现在几点（大数字）。
- `20-time-progress.1h.py`：今天 / 本周 / 本月 / 今年过去了多少（进度条行），不联网。
- `30-btc.10m.py`：BTC 价格，大数字 + 14 天折线 + 详情页，数据来自 CoinGecko 免费接口。

天气、日历、系统这几张是 App 内置的，在 设置 → 小组件 里添加、移除、排序。

#!/bin/sh
# 最小的插件：输出一段 JSON 就是一张卡。每分钟刷新一次（文件名里的 1m）。
echo "{\"title\":\"现在几点\",\"icon\":\"clock\",\"tint\":\"teal\",\"stat\":{\"text\":\"$(date +%H:%M)\",\"subtitle\":\"$(date +%m-%d) 星期$(date +%u | tr 1234567 一二三四五六日)\"}}"

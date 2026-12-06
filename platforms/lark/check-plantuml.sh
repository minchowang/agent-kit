#!/usr/bin/env bash
# 发布飞书画板前检查 PlantUML 的渲染限制。
set -eu
if [ "$#" -eq 0 ]; then
  echo '用法：check-plantuml.sh <图.puml> ...' >&2
  exit 2
fi

awk '
  tolower($0) ~ /defaultfontname/ || $0 ~ /^[[:space:]]*skinparam[[:space:]]+[[:alnum:]_]+[[:space:]]*\{/ {
    print FILENAME ":" FNR "：飞书画板不支持此字体或块状 skinparam 设置"
    bad = 1
  }
  END { if (bad) exit 1 }
' "$@"

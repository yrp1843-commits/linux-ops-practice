#!/usr/bin/env bash
set -euo pipefail
echo "== $(date '+%F %T') $(hostname) =="
echo "负载: $(cut -d' ' -f1-3 /proc/loadavg)"
echo "内存: $(free -m | awk '/^Mem:/{printf "已用 %dMB / 共 %dMB (%.0f%%)", $3, $2, $3/$2*100}')"
echo "磁盘 /: $(df -h / | awk 'NR==2{print $3" / "$2" ("$5")"}')"
echo "运行时间: $(uptime -p)"
echo "监听端口数: $(ss -tln 2>/dev/null | tail -n +2 | wc -l)"
# 阈值告警示例：磁盘使用率超过 80% 报警
use=$(df / | awk 'NR==2{gsub("%","",$5); print $5}')
if [ "$use" -ge 80 ]; then echo "告警: 磁盘使用率 ${use}% 超过 80%"; else echo "磁盘状态: 正常 (${use}%)"; fi

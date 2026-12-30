#!/usr/bin/env bash
# 6 节点 3 主 3 从：三台各双实例，主从交叉分布，16384 槽全部分配
set -euo pipefail
redis-cli --cluster create \
  192.168.9.100:6379 192.168.9.101:6379 192.168.9.102:6379 \
  192.168.9.101:6380 192.168.9.102:6380 192.168.9.100:6380 \
  --cluster-replicas 1
# 验证
redis-cli -h 192.168.9.100 -p 6379 cluster info | grep cluster_state
redis-cli -h 192.168.9.100 -p 6379 cluster nodes

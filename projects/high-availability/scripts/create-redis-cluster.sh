#!/usr/bin/env bash
# Redis 3.2.12 六节点集群组建：3 主（6379）3 从（6380），主从交叉分布
# 3.2 无 redis-cli --cluster 子命令，使用 CLUSTER MEET / ADDSLOTS / REPLICATE 手动组建
set -euo pipefail

# 1. 节点互联（Gossip 传播拓扑，只需介绍给任一节点）
for node in "192.168.9.100 6380" "192.168.9.101 6379" "192.168.9.101 6380" \
            "192.168.9.102 6379" "192.168.9.102 6380"; do
  redis-cli -h 192.168.9.100 -p 6379 cluster meet $node
done
sleep 3

# 2. 分配 16384 个槽位到 3 个主节点
redis-cli -h 192.168.9.100 -p 6379 cluster addslots $(seq 0 5460)
redis-cli -h 192.168.9.101 -p 6379 cluster addslots $(seq 5461 10922)
redis-cli -h 192.168.9.102 -p 6379 cluster addslots $(seq 10923 16383)

# 3. 主从配对（交叉：从节点不在主节点所在机器）
node_id() { redis-cli -h "$1" -p 6379 cluster nodes | awk -v a="$1:6379" '$2==a{print $1}'; }
redis-cli -h 192.168.9.101 -p 6380 cluster replicate "$(node_id 192.168.9.100)"
redis-cli -h 192.168.9.102 -p 6380 cluster replicate "$(node_id 192.168.9.101)"
redis-cli -h 192.168.9.100 -p 6380 cluster replicate "$(node_id 192.168.9.102)"

# 4. 验证
sleep 3
redis-cli -h 192.168.9.100 -p 6379 cluster info | grep -E 'cluster_state|cluster_slots_assigned'
redis-cli -h 192.168.9.100 -p 6379 cluster nodes

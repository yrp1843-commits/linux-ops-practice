# Redis 集群部署与故障转移

## 概述

Redis 集群（Redis Cluster）是 Redis 官方的分布式方案，解决单机 Redis 的两个瓶颈：

- **容量**：全部键空间按 CRC16 哈希划分为 16384 个槽位（slot），由多个主节点分片存储，数据量随节点数水平扩展。
- **高可用**：每个主节点配置从节点，主节点故障时从节点自动升主，集群继续提供读写。

本环境在三台虚拟机上部署 6 节点集群：3 主 3 从，主从交叉分布在不同机器上，任意一台机器整机故障，其上的主节点在其他机器上都有从节点可接管。

## 环境与架构

| 项目 | 内容 |
|---|---|
| 操作系统 | CentOS 7.9 × 3 |
| Redis 版本 | 3.2.12（yum 安装） |
| 节点规划 | 每台双实例，端口 6379 / 6380，共 6 节点 |
| 槽位分配 | 16384 槽全部分配至 3 个主节点 |
| 持久化 | AOF（appendonly yes）+ RDB 快照 |

节点与槽位分布：

```
192.168.9.100:6379  主，槽 0-5460        从节点：192.168.9.101:6380
192.168.9.101:6379  主，槽 5461-10922    从节点：192.168.9.102:6380
192.168.9.102:6379  主，槽 10923-16383   从节点：192.168.9.100:6380
```

主从交叉的目的是避免单机故障同时带走主从：例如 .100 整机宕机，其主节点 .100:6379 的从节点在 .101 上，可正常升主；.100 上的从节点 .100:6380 失效不影响其主节点 .102:6379 的可用性，集群降级为单副本运行但不中断。

## 部署与配置

### 1. 安装

三台执行相同操作。CentOS 7 的 centos-sclo 源已失效，安装时需禁用：

```bash
yum install -y --disablerepo=centos-sclo* redis
redis-server --version    # Redis server v=3.2.12
```

### 2. 节点配置与启动

每台创建两个实例目录，配置、数据与日志按实例隔离：

```bash
mkdir -p /data/redis/6379 /data/redis/6380
```

节点配置模板见仓库 [configs/redis/redis-6379.conf](configs/redis/redis-6379.conf)。实际部署的 6 份配置仅 `port`、`bind`、`dir`、`logfile` 四项随节点变化，其余一致。以 .100:6379 为例（`/data/redis/6379/redis.conf`）：

```ini
port 6379
bind 192.168.9.100
protected-mode no
daemonize yes
dir /data/redis/6379
dbfilename dump.rdb
appendonly yes
cluster-enabled yes
cluster-config-file nodes.conf
cluster-node-timeout 5000
logfile /data/redis/6379/redis.log
```

关键项说明：

- `cluster-enabled yes`：开启集群模式，缺失则节点以单机模式运行，无法加入集群。
- `bind` 绑定本机内网 IP，集群总线与节点间通信均走该地址；`protected-mode no` 允许其他节点连接。
- `cluster-node-timeout 5000`：节点 5 秒无响应判定为疑似故障（PFAIL），达到多数派确认后标记 FAIL 并触发故障转移。
- `cluster-config-file nodes.conf`：集群拓扑状态文件，由 Redis 自动维护，禁止手动修改；重建节点时需连同数据一并清理，否则会带入旧拓扑。

逐台启动双实例并探活：

```bash
redis-server /data/redis/6379/redis.conf
redis-server /data/redis/6380/redis.conf
redis-cli -h 192.168.9.100 -p 6379 ping    # PONG
redis-cli -h 192.168.9.100 -p 6380 ping    # PONG
```

三台共 6 个节点全部返回 PONG 后进入组网。Redis 3.2 无 `redis-cli --cluster` 子命令（5.0 引入），组网通过原生集群命令完成。

![六个节点启动](images/redis-six-nodes-started.jpg)

*图：三台双实例共 6 个节点启动并探活通过。*

### 3. 节点组网（CLUSTER MEET）

节点间通过 Gossip 协议传播拓扑，只需将其他 5 个节点逐个介绍给任一节点，集群即可完成全互联：

```bash
redis-cli -h 192.168.9.100 -p 6379 cluster meet 192.168.9.100 6380
redis-cli -h 192.168.9.100 -p 6379 cluster meet 192.168.9.101 6379
redis-cli -h 192.168.9.100 -p 6379 cluster meet 192.168.9.101 6380
redis-cli -h 192.168.9.100 -p 6379 cluster meet 192.168.9.102 6379
redis-cli -h 192.168.9.100 -p 6379 cluster meet 192.168.9.102 6380
```

等待数秒拓扑收敛后确认节点数：

```bash
redis-cli -h 192.168.9.100 -p 6379 cluster nodes    # 共 6 行
```

### 4. 槽位分配

16384 槽平均分配至 3 个 6379 主节点。`CLUSTER ADDSLOTS` 作用于当前连接的节点，需分别连接三台执行：

```bash
redis-cli -h 192.168.9.100 -p 6379 cluster addslots $(seq 0 5460)
redis-cli -h 192.168.9.101 -p 6379 cluster addslots $(seq 5461 10922)
redis-cli -h 192.168.9.102 -p 6379 cluster addslots $(seq 10923 16383)
```

槽位全部分配后集群状态转为可用：

```bash
redis-cli -h 192.168.9.100 -p 6379 cluster info
# cluster_state:ok
# cluster_slots_assigned:16384
```

### 5. 主从配对

从节点通过主节点 ID 指定复制关系。先从 `cluster nodes` 输出中取得三个 6379 主节点的 ID（第一列，第二列为 IP:端口），再在各 6380 节点上执行 `CLUSTER REPLICATE`，按交叉关系配对：

```bash
# .101:6380 复制 .100:6379
redis-cli -h 192.168.9.101 -p 6380 cluster replicate <.100:6379的节点ID>
# .102:6380 复制 .101:6379
redis-cli -h 192.168.9.102 -p 6380 cluster replicate <.101:6379的节点ID>
# .100:6380 复制 .102:6379
redis-cli -h 192.168.9.100 -p 6380 cluster replicate <.102:6379的节点ID>
```

配对完成后 `cluster nodes` 应显示 3 个 master（带槽位范围）与 3 个 slave（标注所跟随的主节点 ID），`cluster_state` 保持 ok。

![主从配对](images/redis-master-slave-pairing.jpg)

*图：3 主 3 从配对完成，槽位全部分配。*

## 验证方法

### 读写与路由

集群客户端必须使用 `-c` 模式，自动处理 MOVED 重定向到键所在槽位的主节点：

```bash
redis-cli -c -h 192.168.9.100 -p 6379 set name yrp
redis-cli -c -h 192.168.9.100 -p 6379 set city wuhan
redis-cli -c -h 192.168.9.101 -p 6379 get name     # yrp
redis-cli -c -h 192.168.9.102 -p 6379 get city     # wuhan
```

从任意节点均可读写，说明槽位分布与路由正常。

### 故障转移

停掉主节点 .100:6379 模拟故障：

```bash
redis-cli -h 192.168.9.100 -p 6379 shutdown nosave
```

等待故障判定与选举完成（约十余秒）后检查拓扑：原从节点 .101:6380 升为 master 并接管槽 0-5460，数据仍可读：

```bash
redis-cli -h 192.168.9.101 -p 6379 cluster nodes
redis-cli -c -h 192.168.9.101 -p 6379 get name     # yrp
```

![故障升主](images/redis-failover-promoted.jpg)

*图：主节点停机后从节点自动升主，集群继续可用。*

恢复原节点后，它以从节点身份自动重新加入：

```bash
redis-server /data/redis/6379/redis.conf
```

## 常见问题与处理

**槽位分配完成但 cluster_state 仍为 fail**

槽位信息经 Gossip 在节点间传播存在秒级延迟，`cluster_slots_assigned` 未达 16384 时状态保持 fail。等待数秒重新查询即可转为 ok，无需重复分配。若长时间不收敛，检查节点间集群总线端口（节点端口 +10000，即 16379/16380）连通性与防火墙放行情况。

**客户端读写返回 MOVED 或读不到数据**

键按槽位分布在不同主节点，非集群模式连接不会自动跳转。客户端须启用集群模式（redis-cli 加 `-c`，程序接入使用支持 Redis Cluster 的客户端并配置任一节点为种子）。

**CLUSTER REPLICATE 报 ERR Unknown node**

指定的节点 ID 不在当前拓扑中，通常为 ID 抄录错误或目标节点尚未完成组网。重新执行 `cluster nodes` 核对 ID 与 IP:端口对应关系，并确认 6 节点拓扑已收敛后再配对。

**节点重启后拓扑异常或加入失败**

`nodes.conf` 与数据文件中保留了旧拓扑状态。若节点是重建而非原地恢复，需先删除实例目录下的 `nodes.conf`、`dump.rdb` 与 AOF 文件，再以空节点身份重新 meet；原地恢复则保留文件直接启动，节点会自动以从节点身份回归。

**yum 安装报源失效错误**

CentOS 7 官方源已归档，centos-sclo 等源不可用。安装命令加 `--disablerepo=centos-sclo*` 跳过失效源，或切换至归档镜像源。

## 常用命令速查

| 命令 | 用途 |
|---|---|
| `redis-cli -h <IP> -p <端口> ping` | 节点探活 |
| `redis-cli -c -h <IP> -p 6379 set/get <键>` | 集群模式读写 |
| `cluster nodes` | 查看节点拓扑与主从关系 |
| `cluster info` | 查看集群状态与槽位分配 |
| `cluster meet <IP> <端口>` | 将节点加入集群 |
| `cluster addslots <槽位...>` | 为当前节点分配槽位 |
| `cluster replicate <主节点ID>` | 将当前节点设为指定主节点的从节点 |
| `redis-cli -h <IP> -p <端口> shutdown nosave` | 停机模拟故障 |
| `redis-server /data/redis/<端口>/redis.conf` | 按实例配置启动节点 |

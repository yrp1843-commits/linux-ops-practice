# 高可用集群实操

## 项目描述

在三台 CentOS 7 虚拟机上搭建高可用集群，覆盖数据库、缓存和 Web 入口三层。数据库层：部署 MySQL 一主两从 GTID 复制，三台分别配置 server-id、binlog 与 GTID，克隆机删除 auto.cnf 重新生成 UUID 解决复制冲突；部署 MHA 实现主库故障自动切换。缓存层：部署 Redis 6 节点 3 主 3 从集群，每台运行双实例，16384 个槽位全部分配，主从交叉分布。Web 层：两台后端 Nginx 提供服务，前端 Nginx 负载均衡轮询分发请求，Keepalived 配置虚拟 IP（VIP）对外提供统一访问入口。全部组件均做故障模拟验证，而不是只完成安装。

## 项目业绩

1. MySQL 一主两从 GTID 复制搭建完成，克隆机删除 auto.cnf 重新生成 UUID，解决克隆机 UUID 相同导致的复制冲突；
2. 模拟停止 MySQL 主库，MHA 自动选出一台从库升为新主，另一台从库自动改跟新主；向新主写入数据后，从库同步验证通过，原主库恢复后重新接入为从库；
3. Redis 6 节点 3 主 3 从集群搭建完成，16384 个槽位全部分配，集群状态正常；模拟停止一个主节点，其从节点自动升主，原有数据仍可正常读取，节点恢复后重新加入集群；
4. Nginx 双后端负载均衡轮询验证通过，请求可分发到两台后端；模拟停止主节点 Keepalived，虚拟 IP（VIP）自动漂移到备机，通过 VIP 访问 Web 服务不中断，恢复后 VIP 回到主节点。

## 实质性交付物（实操使用的配置文件与脚本）

- [configs/mysql/](configs/mysql/)：三台 MySQL GTID 复制配置（server-id 100/101/102）
- [configs/mha/app1.cnf](configs/mha/app1.cnf)：MHA 自动故障切换配置（密码占位）
- [configs/redis/redis-6379.conf](configs/redis/redis-6379.conf) + [scripts/create-redis-cluster.sh](scripts/create-redis-cluster.sh)：Redis 集群节点配置与建集群命令
- [configs/nginx/lb.conf](configs/nginx/lb.conf)：Nginx 负载均衡 upstream 配置
- [configs/keepalived/](configs/keepalived/)：Keepalived 主/备配置（VIP 192.168.9.200、Nginx 健康检查）

## 详细文档与实操截图

- [MySQL 一主两从 GTID 复制](mysql-replication.md)
- [MHA 自动故障切换](mha-failover.md)
- [Redis 6 节点集群](redis-cluster.md)
- [Nginx 负载均衡 + Keepalived](nginx-keepalived.md)

![MHA 自动故障切换](images/mha-auto-failover.jpg)

![Keepalived VIP 漂移](images/keepalived-vip-drift.jpg)

## 技术栈

MySQL、MHA、Redis、Nginx、Keepalived、CentOS 7

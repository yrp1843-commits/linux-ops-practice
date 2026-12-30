# 实验环境总览

本仓库记录一套在三台 CentOS 7 虚拟机上部署并验证过的运维实验环境，覆盖 Web 服务、数据库、监控、容器与自动化、高可用五个方向。每个项目目录包含实际使用的脚本与配置文件、操作文档和验证截图。

## 机器分工

| 机器 | IP | 系统 | 主要角色 |
|---|---|---|---|
| 原机 | 192.168.9.100 | CentOS 7.9 | 主力节点：多站点 Web、MySQL、Zabbix Server、Prometheus/Grafana、Docker、Ansible 控制端、入口 Nginx（主）、Keepalived MASTER |
| web01 | 192.168.9.101 | CentOS 7.9 | MySQL 从库（后升主）、后端 Web、监控被管节点、Redis 节点 |
| web02 | 192.168.9.102 | CentOS 7.9 | MySQL 从库、后端 Web、入口 Nginx（备）、Keepalived BACKUP、监控被管节点、Redis 节点 |

环境要点：

- 三台之间已配置 SSH 免密登录，Ansible 控制端位于 .100。
- MySQL 5.7.37 二进制安装，socket 为 `/tmp/mysql.sock`，使用 `service mysql start/stop` 启停。
- CentOS 7 官方源已归档，软件安装使用归档镜像源，失效源（如 centos-sclo）在安装命令中禁用。
- 文档中的 IP 为实验内网地址，密码一律以 `<your-password>` 占位。

## 网络与端口规划

| 端口 | 服务 | 部署位置 |
|---|---|---|
| 80 | Nginx 负载均衡入口（VIP 192.168.9.200） | .100 / .102 |
| 8081 / 8082 | Nginx 多站点 site1 / site2 | .100 |
| 8085 | 后端 Web | .101 / .102 |
| 8088 | Docker 容器 myweb | .100 |
| 8080 | Zabbix Web 前端（httpd） | .100 |
| 10051 / 10050 | Zabbix Server / Agent | .100 / 三台 |
| 9090 | Prometheus | .100 |
| 9100 | Node Exporter | 三台 |
| 3000 | Grafana | .100 |
| 3306 | MySQL（一主两从） | 三台 |
| 6379 / 6380 | Redis 集群节点（每台双实例） | 三台 |
| 16379 / 16380 | Redis 集群总线 | 三台 |
| 21 | vsftpd | .100 |
| 2049 | NFS | .100 |

虚拟 IP 192.168.9.200 由 Keepalived 在 .100（MASTER，优先级 100）与 .102（BACKUP，优先级 90）之间漂移，为入口层统一访问地址。

## 项目清单

| 项目 | 内容 | 关键验证 |
|---|---|---|
| AI 应用与自动化 | AI 辅助巡检脚本、配置编写与故障分析工作流 | 巡检脚本实际运行输出 |
| 高可用集群 | MySQL GTID 主从 + MHA 自动切换、Redis 集群、Nginx 负载均衡 + Keepalived | 停主库自动切换、停 Redis 主节点从节点升主、VIP 漂移 |
| 服务器监控 | Zabbix 三台批量监控与邮件报警、Prometheus + Grafana 指标采集 | 停 Agent 触发报警与恢复邮件、三台目标 up 状态 |
| 容器化与自动化 | Docker 镜像构建与容器运行、Ansible 批量配置 | 容器页面可访问、playbook 二次执行 changed=0 |
| 多站点 Web 服务 | Nginx 双站点、MySQL 双库双账号、NFS/FTP 文件共享 | 双站点独立日志、跨库访问被拒绝、挂载读写 |

## 文档索引

**高可用集群**（[项目页](../projects/high-availability/README.md)）

- [MySQL 主从复制](../projects/high-availability/mysql-replication.md)
- [MHA 自动故障切换](../projects/high-availability/mha-failover.md)
- [Redis 集群](../projects/high-availability/redis-cluster.md)
- [Nginx 负载均衡与 Keepalived](../projects/high-availability/nginx-keepalived.md)

**服务器监控**（[项目页](../projects/monitoring/README.md)）

- [Zabbix 批量监控与邮件报警](../projects/monitoring/zabbix.md)
- [Prometheus 与 Grafana](../projects/monitoring/prometheus-grafana.md)

**容器化与自动化**（[项目页](../projects/docker-ansible/README.md)）

- [Docker 容器](../projects/docker-ansible/docker.md)
- [Ansible 自动化运维](../projects/docker-ansible/ansible.md)

**多站点 Web 服务**（[项目页](../projects/multi-site-web/README.md)）

- [Nginx 多站点](../projects/multi-site-web/nginx-multi-site.md)
- [MySQL 多库多账号与备份](../projects/multi-site-web/mysql-multi-db.md)
- [NFS 与 FTP 文件共享](../projects/multi-site-web/nfs-ftp.md)

**AI 应用与自动化**（[项目页](../projects/ai-automation/README.md)）

- 巡检脚本与工作流规则见项目页交付物清单

## 阅读说明

- 操作文档统一结构：概述、环境与架构、部署与配置、验证方法、常见问题与处理、常用命令速查。
- 配置文件与脚本以仓库内 `configs/`、`scripts/` 等目录中的交付物为准，文档引用对应路径。
- 验证截图位于各项目 `images/` 目录，记录故障模拟与恢复的实际结果。

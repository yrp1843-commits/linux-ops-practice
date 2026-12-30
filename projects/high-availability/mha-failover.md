# MHA 自动故障切换操作文档

## 1. 概述

主从复制解决了数据冗余问题，但主库故障时仍需人工将从库提升为新主并调整其余从库的复制指向，恢复时间取决于值守响应。MHA（Master High Availability）在此基础上实现自动故障切换：manager 进程周期性检测主库可用性，主库不可达时自动选出候选从库提升为新主、将其余从库改指向新主，并尽可能补齐差异数据（relay log 补齐与 binlog 抢救）。

本文档记录在 MySQL 一主两从 GTID 复制（见 [mysql-replication.md](mysql-replication.md)）之上部署 MHA 0.58 并完成故障切换验证的操作过程。

## 2. 环境与架构

| 节点 | 地址 | 角色 |
|---|---|---|
| node1 | 192.168.9.100 | 主库、MHA manager |
| node2 | 192.168.9.101 | 从库（候选主库） |
| node3 | 192.168.9.102 | 从库 |

- 操作系统：CentOS 7.9（三台虚拟机）
- MHA 版本：0.58（mha4mysql-node 三台安装，mha4mysql-manager 仅 .100 安装）
- 前提条件：一主两从 GTID 复制正常；三台 SSH 互信；MySQL 中已创建 repl 复制账号与 mha 管理账号
- 检测间隔：ping_interval=3 秒

相关交付物：[configs/mha/app1.cnf](configs/mha/app1.cnf)。

## 3. 部署与配置

### 3.1 安装 Perl 依赖

三台分别安装 MHA 所需 Perl 模块。系统内 centos-sclo 源已失效，需跳过：

```bash
yum install -y --disablerepo=centos-sclo* \
  perl-Config-Tiny perl-Log-Dispatch perl-Parallel-ForkManager perl-DBD-MySQL
```

### 3.2 安装 MHA

安装包无法在虚拟机内直接下载时，先在外部下载后分发至各节点：

```bash
scp /root/mha4mysql-node-0.58-0.el7.noarch.rpm root@192.168.9.101:/root/
scp /root/mha4mysql-node-0.58-0.el7.noarch.rpm root@192.168.9.102:/root/

# 三台分别安装 node 包
rpm -ivh /root/mha4mysql-node-0.58-0.el7.noarch.rpm

# 仅 .100 安装 manager 包
rpm -ivh /root/mha4mysql-manager-0.58-0.el7.noarch.rpm

rpm -qa | grep mha
```

### 3.3 配置 SSH 互信

MHA 通过 SSH 在节点间执行日志补齐与切换操作，要求三台 root 互信：每台生成密钥对，将三台公钥汇总写入每台的 `/root/.ssh/authorized_keys`（目录权限 700，文件权限 600），并逐台验证：

```bash
ssh root@192.168.9.101 hostname -I
ssh root@192.168.9.102 hostname -I
```

### 3.4 编写 MHA 配置

.100 上创建目录并编写 `/etc/masterha/app1.cnf`（仓库版本见 [configs/mha/app1.cnf](configs/mha/app1.cnf)，密码以占位符表示）：

```bash
mkdir -p /etc/masterha /var/log/masterha/app1
```

```ini
[server default]
manager_workdir=/var/log/masterha/app1
manager_log=/var/log/masterha/app1/manager.log
remote_workdir=/tmp
user=mha
password=<your-password>
repl_user=repl
repl_password=<your-password>
ssh_user=root
ping_interval=3

[server1]
hostname=192.168.9.100
candidate_master=1

[server2]
hostname=192.168.9.101
candidate_master=1

[server3]
hostname=192.168.9.102
```

`candidate_master=1` 表示该节点可被选为新主库；.100 与 .101 均标记，.102 不标记，切换时优先提升 .101。

### 3.5 配置检查与启动 manager

```bash
masterha_check_ssh --conf=/etc/masterha/app1.cnf
masterha_check_repl --conf=/etc/masterha/app1.cnf

nohup masterha_manager --conf=/etc/masterha/app1.cnf \
  --remove_dead_master_conf --ignore_last_failover \
  > /var/log/masterha/app1/nohup.log 2>&1 &

masterha_check_status --conf=/etc/masterha/app1.cnf
```

`--remove_dead_master_conf` 表示切换后从配置中移除故障主库段；`--ignore_last_failover` 表示忽略上次切换的时间间隔限制。检查输出 Health is OK、状态为 running 且 PING OK 后，manager 进入监控状态。

![MHA 检查通过](images/mha-check-passed.jpg)

## 4. 验证方法

### 4.1 模拟主库故障

在 .100 停止 MySQL 模拟主库宕机：

```bash
service mysql stop
```

观察 manager 日志 `/var/log/masterha/app1/manager.log`，依次出现主库不可达、选中 .101 为新主、.102 改指向 .101、切换成功（failover completed successfully）。

![MHA 自动切换](images/mha-auto-failover.jpg)

### 4.2 切换后数据验证

新主 .101 写入数据，.102 查询确认同步正常：

```sql
-- .101 执行
insert into ha_test.t1 (msg) values ('12345');
-- .102 执行
select * from ha_test.t1;
```

![切换后验证](images/mha-after-failover.jpg)

### 4.3 旧主恢复为从库

.100 的 MySQL 重新启动后，改指向新主 .101，恢复一主两从拓扑（主 .101，从 .100、.102）：

```bash
service mysql start
```

```sql
stop slave;
reset slave all;
change master to master_host='192.168.9.101', master_user='repl',
  master_password='<your-password>', master_auto_position=1;
start slave;
show slave status\G
```

注意：MHA 完成一次切换后 manager 进程自动退出（一次性设计）。继续监控新拓扑前，需按新拓扑更新 app1.cnf 并重新启动 manager；因启动时使用了 `--remove_dead_master_conf`，原主库段可能已被移除，重启前应核对配置文件完整性。

以上验证均已通过：主库停止后自动切换至 .101，.102 自动改跟新主，新主写入数据正常同步。

## 5. 常见问题与处理

### 5.1 检查时提示脚本未定义

现象：`masterha_check_repl` 提示 shutdown_script、master_ip_failover_script 未定义。

原因：两项为可选脚本，前者用于故障主库的关机隔离，后者用于切换 VIP。本环境未配置 VIP，未设置不影响切换本身。

处理：确认输出 Health is OK 即可继续；生产环境建议配置 master_ip_failover_script 实现 VIP 漂移，使应用连接无感知。

### 5.2 yum 安装 Perl 依赖失败

现象：yum 安装依赖时因软件源错误整体失败。

原因：centos-sclo 源已失效，yum 访问该源时报错中断。

处理：安装命令加 `--disablerepo=centos-sclo*` 跳过失效源（见 3.1）。

### 5.3 虚拟机内无法下载安装包

现象：虚拟机访问外部仓库超时或 DNS 解析失败。

处理：安装包在外部下载后通过 scp 分发至各节点再本地 rpm 安装（见 3.2），不依赖目标机器的外网连通性。

### 5.4 切换后 manager 不再监控

现象：故障切换完成后 manager 进程退出，不再检测新主库。

原因：MHA manager 为一次性设计，完成一次切换即退出。

处理：更新 app1.cnf 为新拓扑（主 .101、从 .100/.102，candidate_master 相应调整）后重新启动 manager，并重新执行检查命令确认状态。

## 6. 常用命令速查

| 命令 | 说明 |
|---|---|
| `masterha_check_ssh --conf=/etc/masterha/app1.cnf` | 检查节点间 SSH 互通 |
| `masterha_check_repl --conf=/etc/masterha/app1.cnf` | 检查复制拓扑健康状态 |
| `masterha_check_status --conf=/etc/masterha/app1.cnf` | 查看 manager 运行状态 |
| `masterha_stop --conf=/etc/masterha/app1.cnf` | 停止 manager |
| `tail -f /var/log/masterha/app1/manager.log` | 实时查看切换日志 |
| `rpm -qa \| grep mha` | 查看 MHA 安装包 |

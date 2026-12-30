# MySQL 主从复制操作文档

## 1. 概述

MySQL 主从复制将主库的数据变更通过 binlog 同步至一台或多台从库，实现数据冗余、读写分离与故障切换的数据基础。本环境采用一主两从拓扑并启用 GTID：每个事务具有全局唯一标识，从库通过 `master_auto_position=1` 自动定位复制位置，主从切换时无需手工计算 binlog 文件与偏移量，为后续 MHA 自动故障切换提供前提。

## 2. 环境与架构

| 节点 | 地址 | 角色 | server-id |
|---|---|---|---|
| node1 | 192.168.9.100 | 主库 | 100 |
| node2 | 192.168.9.101 | 从库 | 101 |
| node3 | 192.168.9.102 | 从库 | 102 |

- 操作系统：CentOS 7.9（三台虚拟机，后两台为克隆机）
- MySQL：二进制安装，数据目录 /usr/local/mysql/data，socket 为 /tmp/mysql.sock
- 复制模式：GTID + ROW 格式 binlog，半同步未启用（异步复制）

相关交付物：[configs/mysql/my-100.cnf](configs/mysql/my-100.cnf)、[my-101.cnf](configs/mysql/my-101.cnf)、[my-102.cnf](configs/mysql/my-102.cnf)。

## 3. 部署与配置

### 3.1 配置复制参数

三台分别在 `/etc/my.cnf` 的 [mysqld] 段追加以下配置，仅 server-id 不同（修改前备份原文件）：

```ini
[mysqld]
server-id=100
log-bin=mysql-bin
binlog-format=ROW
gtid-mode=ON
enforce-gtid-consistency=ON
log-slave-updates=ON
relay-log=relay-bin
master-info-repository=TABLE
relay-log-info-repository=TABLE
```

参数说明：

- `gtid-mode` 与 `enforce-gtid-consistency`：启用 GTID 并强制事务一致性；
- `log-slave-updates`：从库将复制的事务写入自身 binlog，故障切换后新主库可继续向其他从库同步；
- `master-info-repository` / `relay-log-info-repository` 设为 TABLE：复制元数据存入表而非文件，提高崩溃恢复可靠性。

### 3.2 处理克隆机 server_uuid 重复

.101、.102 为整机克隆，数据目录中的 auto.cnf 随克隆一并复制，三台 server_uuid 相同会导致复制异常。删除三台的 auto.cnf 后重启 MySQL，由其重新生成唯一 UUID：

```bash
rm /usr/local/mysql/data/auto.cnf
service mysql restart
```

重启后逐台核查：

```sql
show variables like 'server_uuid';
```

三台 UUID 应互不相同。

### 3.3 创建复制账号

主库 .100 上创建复制账号与 MHA 管理账号（密码以占位符表示，实际部署时替换）：

```bash
/usr/local/mysql/bin/mysql -S /tmp/mysql.sock -uroot
```

```sql
grant replication slave on *.* to 'repl'@'192.168.9.%' identified by '<your-password>';
grant all privileges on *.* to 'mha'@'192.168.9.%' identified by '<your-password>' with grant option;
flush privileges;
```

### 3.4 从库指向主库

在 .101、.102 上分别执行：

```sql
stop slave;
reset slave all;
change master to
  master_host='192.168.9.100',
  master_user='repl',
  master_password='<your-password>',
  master_auto_position=1;
start slave;
show slave status\G
```

`master_auto_position=1` 表示基于 GTID 自动定位复制起点，无需指定 binlog 文件名与位置。

## 4. 验证方法

1. 复制线程状态：两台从库 `show slave status\G` 中 `Slave_IO_Running: Yes`、`Slave_SQL_Running: Yes`，且无 Last_IO_Error / Last_SQL_Error。
2. 数据同步验证：主库写入测试数据：

```sql
create database ha_test;
create table ha_test.t1 (id int primary key auto_increment, msg varchar(50), ts timestamp default current_timestamp);
insert into ha_test.t1 (msg) values ('master-write-ok');
```

两台从库执行 `select * from ha_test.t1;` 均能查到该行记录。

![主从搭建过程](images/mysql-replication-setup.jpg)

![同步验证](images/mysql-sync-verified.jpg)

以上验证均已通过，一主两从 GTID 复制正常运行。

## 5. 常见问题与处理

### 5.1 克隆机 server_uuid 相同

现象：三台 `server_uuid` 一致，复制启动报错或行为异常。

原因：整机克隆复制了数据目录及 auto.cnf。

处理：删除各节点 auto.cnf 并重启 MySQL 重新生成 UUID（见 3.2），克隆部署数据库节点时应作为标准步骤。

### 5.2 初始状态未开启 binlog 与 GTID

现象：检查变量发现 `log_bin=0`、`gtid_mode=OFF`、`server_id=0`。

原因：二进制安装的默认配置未启用复制相关功能。

处理：按 3.1 追加配置段并重启，重启后复查 `show variables like 'gtid_mode';` 应为 ON。

### 5.3 GTID 一致性约束导致语句被拒绝

现象：启用 `enforce-gtid-consistency=ON` 后，含 `CREATE TABLE ... SELECT`、临时表等不支持 GTID 的语句执行报错。

原因：GTID 模式要求每个事务可被唯一标识与安全重放，部分语句不满足该约束。

处理：改写为等价的受支持语句（如拆分建表与插入）；这是 GTID 复制的固有约束，应用侧需规避此类写法。

### 5.4 连接 MySQL 报 socket 错误

现象：直接执行 `mysql -uroot` 无法连接。

原因：本环境 socket 路径为 /tmp/mysql.sock，非默认位置。

处理：连接时指定 `-S /tmp/mysql.sock`，或在 my.cnf 的 [client] 段统一配置 socket 路径。

## 6. 常用命令速查

| 命令 | 说明 |
|---|---|
| `service mysql start/stop/restart` | 启停 MySQL 服务 |
| `/usr/local/mysql/bin/mysql -S /tmp/mysql.sock -uroot` | 本地连接 MySQL |
| `show master status;` | 查看主库 binlog 与 GTID 状态 |
| `show slave status\G` | 查看从库复制状态 |
| `stop slave; start slave;` | 停止 / 启动复制 |
| `show variables like 'server_uuid';` | 查看节点 UUID |
| `show variables like 'gtid_mode';` | 查看 GTID 模式 |
| `show binary logs;` | 查看 binlog 文件列表 |

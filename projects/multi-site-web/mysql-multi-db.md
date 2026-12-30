# MySQL 多库多账号与备份

## 概述

一台 MySQL 实例承载多个业务系统时，数据库账号必须按最小权限原则隔离：每个业务一个数据库、一个独立账号，账号仅能操作自身数据库。某一业务被攻破或出现误操作时，影响范围被限制在该业务内，不波及同实例的其他系统。

备份是数据保护的底线。mysqldump 将数据库结构与数据导出为 SQL 文件，可用于误删恢复、迁移和灾难恢复；备份完成后必须验证文件完整性，未经验证的备份不能视为有效备份。

本文记录双库双账号的创建、权限隔离验证和 mysqldump 备份过程。

## 环境与架构

| 项目 | 说明 |
|---|---|
| 操作系统 | CentOS 7.9 |
| 主机 | 192.168.9.100 |
| MySQL | 5.7.37，端口 3306 |
| socket | `/tmp/mysql.sock`（非默认位置，客户端命令需显式指定） |
| 数据库 | `site1db`、`site2db` |
| 账号 | `site1_user`、`site2_user`，来源均为 `localhost` |
| 备份目录 | `/root/backup/` |

```text
MySQL 192.168.9.100:3306
  ├─ site1db ← site1_user（仅本库权限）
  └─ site2db ← site2_user（仅本库权限）

site1_user 访问 site2db → ERROR 1044（隔离生效）
```

初始化 SQL 与备份脚本见仓库内交付物：

- [configs/mysql/init-databases.sql](configs/mysql/init-databases.sql)
- [scripts/mysql-backup.sh](scripts/mysql-backup.sh)

## 部署与配置

### 1. 连接 MySQL

本机 MySQL 的 socket 位于 `/tmp/mysql.sock`，所有客户端命令均需带 `-S` 参数指定：

```bash
mysql -uroot -S /tmp/mysql.sock
```

### 2. 创建数据库与账号

```sql
CREATE DATABASE site1db;
CREATE DATABASE site2db;

CREATE USER 'site1_user'@'localhost' IDENTIFIED BY '<your-password>';
CREATE USER 'site2_user'@'localhost' IDENTIFIED BY '<your-password>';
```

### 3. 按最小权限授权

授权范围精确到单个数据库，不授予全局权限：

```sql
GRANT ALL PRIVILEGES ON site1db.* TO 'site1_user'@'localhost';
GRANT ALL PRIVILEGES ON site2db.* TO 'site2_user'@'localhost';
FLUSH PRIVILEGES;
```

### 4. 备份

```bash
mkdir -p /root/backup
mysqldump -uroot -S /tmp/mysql.sock site1db > /root/backup/site1db.sql
mysqldump -uroot -S /tmp/mysql.sock site2db > /root/backup/site2db.sql
ls -lh /root/backup/
```

恢复时将备份文件导入目标库：

```bash
mysql -uroot -S /tmp/mysql.sock site1db < /root/backup/site1db.sql
```

周期性备份使用仓库内 [scripts/mysql-backup.sh](scripts/mysql-backup.sh)，按日期命名并保留最近 7 天，可挂载到 crontab 定时执行。

## 验证方法

1. 越界访问应被拒绝，这是隔离生效的标志：

```bash
mysql -usite1_user -p -S /tmp/mysql.sock -e "USE site2db;"
# ERROR 1044 (42000): Access denied for user 'site1_user'@'localhost' to database 'site2db'
```

2. 本库访问正常：

```bash
mysql -usite1_user -p -S /tmp/mysql.sock -e "USE site1db; SHOW TABLES;"
```

3. 核对账号与授权范围：

```sql
SHOW DATABASES;
SELECT user, host FROM mysql.user;
SHOW GRANTS FOR 'site1_user'@'localhost';
```

授权结果应仅包含 `site1db.*` 一条。

4. 确认备份文件存在且非空，并检查文件头内容：

```bash
ls -lh /root/backup/
head /root/backup/site1db.sql
```

## 常见问题与处理

### 连接报 Can't connect to local MySQL server through socket

本机 MySQL 并非标准路径安装，socket 不在客户端默认位置。定位 socket 实际路径：

```bash
find / -name "mysql.sock" 2>/dev/null
```

确认后所有 `mysql`、`mysqldump` 命令统一加 `-S /tmp/mysql.sock`。该问题在后续 Zabbix 部署中同样出现，服务端配置的 `DBSocket` 也必须与实际路径一致。

### 跨库访问报 ERROR 1044

这是最小权限的预期结果，不是配置错误。判断标准：访问本库正常、访问其他库被拒，隔离配置正确；若本库也无法访问，再检查授权语句中的库名与 `FLUSH PRIVILEGES` 是否执行。

### 备份文件为 0 字节

mysqldump 执行失败（如未指定 socket、认证失败）时，重定向仍会创建空文件，错误容易被忽略。处理原则：备份后立即检查文件大小并抽查文件头；脚本化备份时检查 mysqldump 退出码，失败时告警而不是生成空文件。

### 认证报 ERROR 1045 Access denied

排查顺序：确认账号来源 host 与连接方式匹配（`localhost` 账号仅限本机 socket 连接）；用 root 查询 `mysql.user` 核对账号存在性；密码遗忘时由 root 重置：

```sql
ALTER USER 'site1_user'@'localhost' IDENTIFIED BY '<your-password>';
FLUSH PRIVILEGES;
```

## 常用命令速查

| 命令 | 用途 |
|---|---|
| `mysql -uroot -S /tmp/mysql.sock` | root 登录 |
| `ss -tlnp \| grep 3306` | 确认 MySQL 监听状态 |
| `CREATE DATABASE <db>;` | 创建数据库 |
| `GRANT ALL PRIVILEGES ON <db>.* TO '<user>'@'localhost';` | 单库授权 |
| `SHOW GRANTS FOR '<user>'@'localhost';` | 查看账号权限 |
| `mysqldump -uroot -S /tmp/mysql.sock <db> > <file>.sql` | 备份数据库 |
| `mysql -uroot -S /tmp/mysql.sock <db> < <file>.sql` | 恢复数据库 |
| `find / -name "mysql.sock" 2>/dev/null` | 定位 socket 路径 |

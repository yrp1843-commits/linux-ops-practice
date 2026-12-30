# Zabbix 三台监控与邮件报警

## 概述

Zabbix 是集中式监控系统：被监控主机部署 Agent 采集 CPU、内存、磁盘、服务状态等指标并上报 Server，Server 负责数据存储、触发器判定和报警通知，Web 前端提供主机状态与问题视图。相比人工巡检，监控系统的价值在于故障发生时主动报警，缩短发现时间。

本文记录 Zabbix 5.0 监控中心与三台主机 Agent 的部署、模板接入、快速心跳监控项、QQ 邮箱 SMTP 中文报警，以及停 Agent 模拟故障的报警闭环验证。

## 环境与架构

| 项目 | 说明 |
|---|---|
| 操作系统 | CentOS 7.9，三台虚拟机 |
| 监控中心 | 192.168.9.100：Zabbix Server、Agent、Web 前端、MySQL |
| 被监控主机 | web01（192.168.9.101）、web02（192.168.9.102），仅部署 Agent |
| Zabbix | 5.0，Server 端口 10051，Agent 端口 10050 |
| Web 前端 | httpd 8080 + PHP 7.2，`http://192.168.9.100:8080/zabbix` |
| 数据库 | MySQL 5.7.37，socket `/tmp/mysql.sock` |
| 报警通道 | QQ 邮箱 SMTP（smtp.qq.com:465，SSL），中文报警与恢复模板 |

```text
192.168.9.100（监控中心）          web01 .101      web02 .102
┌────────────────────────┐         ┌─────────┐     ┌─────────┐
│ Zabbix Server          │ ←─上报─ │  Agent  │     │  Agent  │
│ Zabbix Agent（自监控）  │         └─────────┘     └─────────┘
│ Web 前端 httpd:8080     │
│ MySQL（监控数据）       │  故障 → SMTP → 报警邮件
└────────────────────────┘
```

Agent 配置见仓库内交付物 [configs/zabbix/zabbix_agentd.conf](configs/zabbix/zabbix_agentd.conf)。

## 部署与配置

### 1. 监控中心安装（192.168.9.100）

```bash
yum install -y zabbix-server-mysql zabbix-agent
```

创建 Zabbix 数据库与账号并导入初始表结构：

```bash
mysql -uroot -S /tmp/mysql.sock -e "CREATE DATABASE zabbix CHARACTER SET utf8mb4;"
mysql -uroot -S /tmp/mysql.sock -e "CREATE USER 'zabbix'@'localhost' IDENTIFIED BY '<your-password>';"
mysql -uroot -S /tmp/mysql.sock -e "GRANT ALL ON zabbix.* TO 'zabbix'@'localhost';"
zcat /usr/share/doc/zabbix-server-mysql*/create.sql.gz | mysql -uzabbix -p -S /tmp/mysql.sock zabbix
```

### 2. Server 数据库连接配置

`/etc/zabbix/zabbix_server.conf` 关键项：

```ini
DBName=zabbix
DBUser=zabbix
DBPassword=<your-password>
DBSocket=/tmp/mysql.sock
```

`DBSocket` 必须与本机 MySQL 实际 socket 路径一致，否则 Server 无法连接数据库。

### 3. Web 前端

Zabbix 5.0 前端要求 PHP 7.2 以上，CentOS 7 自带 PHP 版本不足。处理方式：切换清华 vault 归档源，从 SCL 源安装 rh-php72 系列包与系统 PHP 共存；前端文件手动部署至 `/var/www/html/`；httpd 监听端口改为 8080（80 端口已被 Nginx 占用）。

```bash
grep '^Listen' /etc/httpd/conf/httpd.conf   # Listen 8080
systemctl enable httpd zabbix-server zabbix-agent php-fpm
systemctl restart httpd zabbix-server zabbix-agent php-fpm
```

### 4. 克隆机处理（web01、web02）

克隆机由监控中心整盘克隆，带有 Server、httpd、php-fpm 等中心服务。仅保留 Agent，其余服务停止并禁用自启，避免资源占用与服务冲突：

```bash
systemctl stop zabbix-server httpd php-fpm
systemctl disable zabbix-server httpd php-fpm
```

Agent 配置 `/etc/zabbix/zabbix_agentd.conf` 指向监控中心，Hostname 与 Web 端主机名严格一致：

```ini
Server=192.168.9.100
ServerActive=192.168.9.100
Hostname=web01
```

```bash
systemctl enable zabbix-agent
systemctl restart zabbix-agent
```

### 5. 主机接入与模板

Web 前端中为三台主机创建主机条目：Agent 接口填写对应 IP 与 10050 端口，关联 `Template OS Linux` 模板，获得 CPU、内存、磁盘、网络等标准监控项。主机可用性 ZBX 图标变绿表示数据采集正常。

### 6. 快速心跳监控项

模板默认采集间隔较长，故障发现延迟明显。为 web02 增加快速心跳：监控项键值 `agent.hostname`，更新间隔 10s；触发器使用 `nodata` 函数，20 秒无数据判定故障。

### 7. 邮件报警

- 报警媒介类型 Email：SMTP 服务器 `smtp.qq.com`，端口 465，启用 SSL，认证密码使用 QQ 邮箱 SMTP 授权码；
- Admin 用户绑定报警媒介（收件邮箱）；
- 动作配置：触发器严重性达到警告以上时发送报警消息，并配置恢复操作；
- 报警与恢复消息模板改为中文，包含主机名、问题名称与发生时间，确保值班人员可直接定位故障。

## 验证方法

1. 服务与端口状态：

```bash
systemctl is-active zabbix-server httpd php-fpm zabbix-agent
ss -tlnp | grep -E '8080|10051|10050'
```

四项服务均为 `active`，8080/10051/10050 均在监听。

2. Web 前端登录 `http://192.168.9.100:8080/zabbix`，三台主机 ZBX 图标全绿，最新数据持续更新。
3. 故障模拟与报警闭环：在 web02 停止 Agent，Web 端主机变红、问题列表出现心跳触发项，约 3 分钟内收到中文报警邮件；恢复 Agent 后收到中文恢复邮件，问题自动关闭。

```bash
# web02 模拟故障
systemctl stop zabbix-agent
# web02 恢复
systemctl start zabbix-agent
```

报警、恢复邮件均送达且问题自动关闭，确认报警链路完整可用。

## 常见问题与处理

### CentOS 7 源失效与 PHP 版本不足

官方源下线导致 yum 安装 404，自带 PHP 低于前端要求。处理：切换清华 vault 归档源解决软件源问题；PHP 7.2 从 vault 的 SCL 源安装。在老旧系统部署时，软件源可用性与运行时版本是优先确认项。

### Zabbix Server 启动失败

优先查看 Server 日志定位原因：

```bash
tail -50 /var/log/zabbix/zabbix_server.log
```

本环境实际原因是 `DBSocket` 未指向 `/tmp/mysql.sock`，Server 连不上数据库。核对 `DBName`、`DBUser`、`DBPassword`、`DBSocket` 四项后重启。

### 主机已添加但无数据

按三项排查：Agent 服务是否运行；Agent 配置 `Server` 是否指向监控中心；Agent `Hostname` 与 Web 端主机名是否完全一致。

```bash
systemctl status zabbix-agent
grep -E '^Server=|^ServerActive=|^Hostname=' /etc/zabbix/zabbix_agentd.conf
```

同时确认网络连通与防火墙放行 10050 端口。克隆机还需确认 MAC/IP 冲突已处理、网卡地址正确，否则 Agent 上报来源异常。

### 克隆机服务冲突与资源占用

克隆机携带监控中心的全部服务，未清理时 Server、httpd 在被监控主机上空跑。克隆完成后统一清理非本机角色的服务与身份信息，仅保留 Agent。

### 报警邮件未送达

先查「报表 → 动作日志」的发送记录与失败原因，再分段验证：媒介类型测试发信确认 SMTP 通道（授权码、465 端口与 SSL 配置），通道正常后再检查动作条件与收件人绑定。

### 报警延迟

模板监控项采集间隔长导致触发滞后。关键主机增加 10 秒采集的心跳监控项与 `nodata` 20 秒触发器，实测报警邮件约 3 分钟内送达（含邮件通道延迟）。

## 常用命令速查

| 命令 | 用途 |
|---|---|
| `systemctl restart zabbix-server zabbix-agent httpd php-fpm` | 重启监控中心全套服务 |
| `systemctl is-active zabbix-server httpd php-fpm zabbix-agent` | 查看服务状态 |
| `tail -50 /var/log/zabbix/zabbix_server.log` | 查看 Server 日志 |
| `grep -E '^Server=\|^Hostname=' /etc/zabbix/zabbix_agentd.conf` | 核对 Agent 配置 |
| `ss -tlnp \| grep -E '8080\|10051\|10050'` | 查看前端/Server/Agent 端口 |
| `mysql -uzabbix -p -S /tmp/mysql.sock -e "USE zabbix; SHOW TABLES;"` | 验证 Zabbix 数据库 |

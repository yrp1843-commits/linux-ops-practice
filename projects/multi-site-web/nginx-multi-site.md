# Nginx 多站点与巡检脚本

## 概述

在一台服务器上同时托管多个网站是常见的部署形态：官网、商城、管理后台共用一台机器，通过 Nginx 虚拟主机（Virtual Host）按端口或域名区分站点，各站点使用独立的根目录和日志文件，互不干扰。生产环境通常以域名区分，原理与端口区分一致。

巡检脚本将日常检查项（负载、内存、磁盘、关键服务状态）固化为一条命令，作为人工巡检和后续定时任务、监控接入的基础。

本文记录在单机上部署两个 Nginx 站点（8081/8082）并编写巡检脚本的完整过程。

## 环境与架构

| 项目 | 说明 |
|---|---|
| 操作系统 | CentOS 7.9 |
| 主机 | 192.168.9.100 |
| Nginx | 1.25 |
| 站点一 | `http://192.168.9.100:8081/`，根目录 `/data/www/site1` |
| 站点二 | `http://192.168.9.100:8082/`，根目录 `/data/www/site2` |
| 巡检脚本 | `/root/patrol.sh` |

```text
浏览器
  ├─ :8081 → Nginx → /data/www/site1/index.html
  └─ :8082 → Nginx → /data/www/site2/index.html

/root/patrol.sh → 负载 / 内存 / 磁盘 / 服务状态
```

配置文件见仓库内交付物：

- [configs/nginx/site1.conf](configs/nginx/site1.conf)
- [configs/nginx/site2.conf](configs/nginx/site2.conf)

## 部署与配置

### 1. 巡检脚本

脚本内容如下，检查时间、CPU 负载、内存、磁盘和关键服务状态：

```bash
#!/bin/bash
echo "===== 时间 ====="
date
echo "===== CPU 负载 ====="
uptime
echo "===== 内存 ====="
free -h
echo "===== 磁盘 ====="
df -h
echo "===== 关键服务 ====="
systemctl is-active nginx
systemctl is-active sshd
```

写入 `/root/patrol.sh` 后赋予执行权限：

```bash
chmod +x /root/patrol.sh
/root/patrol.sh
```

### 2. 站点目录与首页

```bash
mkdir -p /data/www/site1 /data/www/site2
echo "site1 OK" > /data/www/site1/index.html
echo "site2 OK" > /data/www/site2/index.html
```

首页内容写入站点标识，便于验证请求落到了正确的站点。

### 3. 虚拟主机配置

每个站点一个配置文件，放在 `/etc/nginx/conf.d/` 下，Nginx 启动时自动加载。site1 配置如下，site2 仅端口、根目录和日志名不同：

```nginx
server {
    listen 8081;
    server_name _;
    root /data/www/site1;
    index index.html;
    access_log /var/log/nginx/site1.access.log;
    error_log /var/log/nginx/site1.error.log;
}
```

配置要点：

- `listen`：站点监听端口，本环境以端口区分站点；
- `server_name _`：不限制域名，生产环境替换为实际域名；
- `root` / `index`：站点根目录与默认首页；
- `access_log` / `error_log`：每站点独立日志，流量分析和故障排查时按站点隔离，避免日志互相淹没。

### 4. 检查配置并启动

配置变更遵循先检查、后生效的顺序，避免错误配置导致服务中断：

```bash
nginx -t
systemctl enable nginx
systemctl restart nginx
```

防火墙放行站点端口：

```bash
firewall-cmd --add-port=8081/tcp --permanent
firewall-cmd --add-port=8082/tcp --permanent
firewall-cmd --reload
```

## 验证方法

1. 执行巡检脚本，确认五段输出完整，关键服务状态为 `active`：

```bash
/root/patrol.sh
```

2. 本机验证两个站点响应内容：

```bash
curl http://127.0.0.1:8081/    # 返回 site1 OK
curl http://127.0.0.1:8082/    # 返回 site2 OK
```

3. 外部浏览器访问 `http://192.168.9.100:8081/` 与 `http://192.168.9.100:8082/`，分别显示对应站点内容。
4. 确认独立日志已生成：

```bash
ls -lh /var/log/nginx/
```

site1、site2 各自的 access.log 与 error.log 均存在，且访问记录写入对应站点日志。

## 常见问题与处理

### yum 安装软件报 404 / 源失效

CentOS 7 已停止维护，官方源下线，默认源地址失效。处理方式是切换到镜像站的 CentOS 7 归档源（清华 vault、华为云镜像等），重建缓存后安装：

```bash
yum clean all && yum makecache
```

归档源仍无法提供的包，从镜像站下载 rpm 后手动安装：

```bash
rpm -ivh <package>.rpm
```

### Nginx 启动失败

先执行 `nginx -t`，输出会指出出错的配置文件与行号，常见原因是配置语法错误或端口被占用。端口占用排查：

```bash
ss -tlnp | grep 8081
```

确认占用进程后，更换站点端口或停止占用进程，再重新检查配置并启动。

### 本机 curl 正常、外部访问超时

本机验证通过说明 Nginx 与站点配置无误，问题在网络层：检查防火墙是否放行 8081/8082，规则变更后需执行 `firewall-cmd --reload` 生效，并用 `firewall-cmd --list-ports` 核对。

## 常用命令速查

| 命令 | 用途 |
|---|---|
| `nginx -v` | 查看 Nginx 版本 |
| `nginx -t` | 检查配置语法 |
| `systemctl restart nginx` | 重启 Nginx |
| `systemctl is-active nginx` | 查看服务状态 |
| `ss -tlnp \| grep 8081` | 查看端口监听与占用进程 |
| `curl http://127.0.0.1:8081/` | 本机验证站点响应 |
| `tail -f /var/log/nginx/site1.access.log` | 实时查看站点访问日志 |
| `firewall-cmd --list-ports` | 查看防火墙已放行端口 |
| `/root/patrol.sh` | 执行巡检脚本 |

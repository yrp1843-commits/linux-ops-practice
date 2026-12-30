# Nginx 负载均衡与 Keepalived 高可用

## 概述

本方案为网站入口层高可用，由两个组件分工：

- **Nginx 负载均衡**：在多台后端之间分发请求，解决单台后端性能与单点问题。默认轮询（round-robin）策略，请求依次分发至各后端。
- **Keepalived**：基于 VRRP 协议在两台 Nginx 之间维护虚拟 IP（VIP）。VIP 平时绑定在主节点，主节点或其 Nginx 进程故障时 VIP 自动漂移至备节点，客户端始终访问同一入口地址，无需感知切换。

请求链路：客户端 → VIP 192.168.9.200 → Nginx（主/备）→ 后端池轮询分发。任意一台后端或一台入口 Nginx 故障，服务不中断。

## 环境与架构

| 机器 | 角色 | 监听端口 |
|---|---|---|
| 192.168.9.100 | 入口 Nginx（主）+ Keepalived MASTER（优先级 100） | 80 |
| 192.168.9.101 | 后端 Web | 8085 |
| 192.168.9.102 | 后端 Web + 入口 Nginx（备）+ Keepalived BACKUP（优先级 90） | 8085、80 |

- 操作系统 CentOS 7.9，Nginx 1.25，网卡 ens33。
- VIP 为 192.168.9.200/24，部署前已确认该地址未被占用。
- .102 同时承担后端与备用入口两个角色，8085 与 80 端口互不冲突，配置分文件管理。
- 两台入口 Nginx 的负载均衡配置完全一致，保证 VIP 漂移至任一台都能独立分发。
- 后端页面返回自身 IP（`backend <本机IP>`），用于验证分发结果。

```
客户端 http://192.168.9.200/        VIP
              │
     ┌────────┴────────┐
     │                 │
.100 Nginx（主）   .102 Nginx（备）   入口层，VIP 平时在 .100
     └────────┬────────┘
           轮询分发
        ┌─────┴─────┐
        │           │
  .101:8085    .102:8085             后端层
```

## 部署与配置

### 1. 后端 Web（.101、.102）

两台后端配置相同，仅页面内容为各自 IP：

```bash
mkdir -p /data/www
echo "backend 192.168.9.101" > /data/www/index.html    # .102 改为自身 IP
```

`/etc/nginx/conf.d/backend.conf`：

```nginx
server {
    listen 8085;
    root /data/www;
    index index.html;
}
```

校验并平滑重载后自测：

```bash
nginx -t && nginx -s reload
curl -s http://192.168.9.101:8085/    # backend 192.168.9.101
curl -s http://192.168.9.102:8085/    # backend 192.168.9.102
```

### 2. 负载均衡（.100、.102）

两台入口写入相同的 `/etc/nginx/conf.d/lb.conf`，仓库内交付物见 [configs/nginx/lb.conf](configs/nginx/lb.conf)：

```nginx
upstream webpool {
    server 192.168.9.101:8085;
    server 192.168.9.102:8085;
}
server {
    listen 80 default_server;
    location / {
        proxy_pass http://webpool;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
    }
}
```

要点：

- `upstream webpool` 定义后端池，默认轮询；后端故障时 Nginx 自动将其暂时摘除，请求分发至存活后端。
- `default_server` 声明该站点接管 80 端口，避免请求落入 Nginx 自带默认站点（见常见问题）。
- `X-Real-IP` 将客户端真实 IP 透传后端，保证后端日志记录的是访问者地址而非入口机地址。

两台分别校验重载：

```bash
nginx -t && nginx -s reload
```

### 3. Keepalived（.100 主、.102 备）

完整配置见仓库交付物：主节点 [configs/keepalived/keepalived-master.conf](configs/keepalived/keepalived-master.conf)，备节点 [configs/keepalived/keepalived-backup.conf](configs/keepalived/keepalived-backup.conf)，部署至 `/etc/keepalived/keepalived.conf`（覆盖发行版默认配置）。两份仅 `router_id`、`state`、`priority` 三项不同。主节点配置：

```ini
global_defs {
    router_id LVS_100
}
vrrp_script chk_nginx {
    script "killall -0 nginx"
    interval 2
    weight -20
}
vrrp_instance VI_1 {
    state MASTER
    interface ens33
    virtual_router_id 51
    priority 100
    advert_int 1
    authentication {
        auth_type PASS
        auth_pass <your-password>
    }
    virtual_ipaddress {
        192.168.9.200/24
    }
    track_script {
        chk_nginx
    }
}
```

关键项说明：

- `virtual_router_id 51` 为 VRRP 组标识，两台必须一致；`priority` 高者为主（100 对 90）。
- `vrrp_script chk_nginx` 每 2 秒检测 Nginx 进程，进程不存在时优先级扣减 20。主节点 Nginx 故障时其有效优先级降至 80，低于备机 90，VIP 随之漂移——即入口进程级故障也能切换，不依赖整机宕机。
- `authentication` 为 VRRP 通告认证，两台口令须一致，部署时替换占位符。
- 老版本 Keepalived 对配置格式敏感，块结构必须多行书写（见常见问题）。

两台启动并设开机自启：

```bash
systemctl restart keepalived
systemctl enable keepalived
```

确认 VIP 归属：主节点 .100 应持有 VIP，备节点 .102 不应持有：

```bash
ip addr show ens33 | grep 192.168.9.200
# .100: inet 192.168.9.200/24 scope global secondary ens33
# .102: 无输出
```

## 验证方法

### 轮询分发

连续请求入口地址，响应应在两台后端间交替：

```bash
for i in 1 2 3 4; do curl -s http://192.168.9.100/; done
# backend 192.168.9.101
# backend 192.168.9.102
# backend 192.168.9.101
# backend 192.168.9.102
```

备用入口 .102:80 同样验证，确保 VIP 漂移后分发能力一致。

![轮询后端](images/nginx-round-robin-backends.jpg)

*图：连续请求交替返回两台后端 IP，轮询分发正常。*

### VIP 访问与漂移

浏览器或 curl 访问 VIP，刷新时后端 IP 轮换：

```bash
curl -s http://192.168.9.200/
```

模拟主节点故障，停掉 .100 的 Keepalived：

```bash
# .100 执行
systemctl stop keepalived
```

数秒后在 .102 检查，VIP 已漂移且服务可达：

```bash
ip addr show ens33 | grep 192.168.9.200    # VIP 出现在 .102
curl -s http://192.168.9.200/              # 正常返回后端页面
```

![VIP 漂移](images/keepalived-vip-drift.jpg)

*图：停掉 .100 的 Keepalived 后 VIP 漂移至 .102，访问不中断。*

恢复 .100 的 Keepalived 后，因其优先级更高，VIP 自动抢占回 .100：

```bash
systemctl start keepalived
```

![VIP 恢复](images/keepalived-vip-recovered.jpg)

*图：.100 恢复后 VIP 回到主节点。*

## 常见问题与处理

**访问 80 端口返回 Nginx 欢迎页**

Nginx 自带默认站点同样监听 80，未声明 `default_server` 时请求被默认站点接管。负载均衡站点须写 `listen 80 default_server;` 明确接管，并确认无其他站点重复声明 default_server。

**Keepalived 已启动但 VIP 不出现，日志报 Unknown keyword**

老版本 Keepalived 解析器不支持单行块写法，如 `authentication { auth_type PASS; auth_pass <your-password> }` 会解析失败。所有块结构改为多行书写（每项一行）后重启即恢复。排查日志：

```bash
journalctl -u keepalived -n 20
```

**两台同时持有 VIP（脑裂）**

两台均自认为 MASTER 时出现。检查备机 `state` 是否误写 MASTER、`priority` 是否与主节点相同或更高、`virtual_router_id` 与认证口令是否一致，以及 VRRP 通告（组播 224.0.0.18）是否被防火墙拦截。

**浏览器刷新后端 IP 不轮换**

浏览器复用 keepalive 连接，同一连接内的请求被分发至同一后端，属正常现象。验证轮询应使用 curl 连续发起新连接；如需会话保持或按连接分发的效果评估，应结合 upstream 的 keepalive 与负载策略单独设计。

**VIP 已漂移但访问超时**

先确认漂移目标机入口 Nginx 与后端均正常（分别 curl 本机 80 与后端 8085），再检查客户端 ARP 缓存未更新导致的旧 MAC 指向，等待数秒或清除 ARP 缓存后重试。

## 常用命令速查

| 命令 | 用途 |
|---|---|
| `nginx -t && nginx -s reload` | 校验配置并平滑重载 |
| `curl -s http://192.168.9.200/` | 访问 VIP 验证分发 |
| `ip addr show ens33 \| grep 192.168.9.200` | 查看 VIP 归属 |
| `systemctl restart/stop/start keepalived` | 启停 Keepalived |
| `systemctl status keepalived` | 查看 Keepalived 运行状态 |
| `journalctl -u keepalived -n 20` | 查看 Keepalived 日志 |

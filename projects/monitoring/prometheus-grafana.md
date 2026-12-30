# Prometheus 与 Grafana 监控

## 概述

Prometheus 采用拉取（pull）模型采集指标：Node Exporter 在每台主机暴露 CPU、内存、磁盘、网络等主机指标，Prometheus 按固定间隔抓取并以时间序列存储，支持 PromQL 查询与告警规则。Grafana 负责可视化，将指标绘制为趋势图，便于判断资源是缓慢增长还是突发冲高。

与 Zabbix 的分工：Zabbix 侧重故障报警通知，Prometheus + Grafana 侧重指标趋势分析，两者可并行部署。

本文记录三台主机的 Node Exporter 部署、Prometheus 抓取配置、Grafana 数据源与仪表盘建设。

## 环境与架构

| 主机 | 组件 | 端口 |
|---|---|---|
| 192.168.9.100 | Prometheus 2.54.1、Grafana 11.2.0、Node Exporter 1.8.2 | 9090、3000、9100 |
| web01（192.168.9.101） | Node Exporter 1.8.2 | 9100 |
| web02（192.168.9.102） | Node Exporter 1.8.2 | 9100 |

操作系统均为 CentOS 7.9。Prometheus 每 15 秒抓取三台 Node Exporter，Grafana 仪表盘 Node Monitor 3 展示 CPU、内存、磁盘使用率与在线目标数，地址 `http://192.168.9.100:3000/d/node3`。

配置文件见仓库内交付物：

- [configs/prometheus/prometheus.yml](configs/prometheus/prometheus.yml)
- [configs/prometheus/alerts.yml](configs/prometheus/alerts.yml)
- [configs/grafana/node-monitor-dashboard.json](configs/grafana/node-monitor-dashboard.json)
- [configs/systemd/node_exporter.service](configs/systemd/node_exporter.service)

## 部署与配置

### 1. Node Exporter（三台）

安装包分发至各主机后解压部署，注册为 systemd 服务并设置开机自启：

```bash
tar xf node_exporter-1.8.2.linux-amd64.tar.gz
cp node_exporter-1.8.2.linux-amd64/node_exporter /usr/local/bin/
systemctl daemon-reload
systemctl enable node_exporter
systemctl start node_exporter
curl http://127.0.0.1:9100/metrics | head
```

服务单元文件见 [configs/systemd/node_exporter.service](configs/systemd/node_exporter.service)。`/metrics` 能返回指标文本即探头工作正常。

### 2. Prometheus（192.168.9.100）

```bash
tar xf prometheus-2.54.1.linux-amd64.tar.gz
mv prometheus-2.54.1.linux-amd64 /usr/local/prometheus
```

抓取配置 `/usr/local/prometheus/prometheus.yml` 在默认自监控任务基础上新增 node 任务：

```yaml
global:
  scrape_interval: 15s

scrape_configs:
  - job_name: 'prometheus'
    static_configs:
      - targets: ['localhost:9090']
  - job_name: 'node'
    static_configs:
      - targets: ['192.168.9.100:9100', '192.168.9.101:9100', '192.168.9.102:9100']
```

启动前用 promtool 校验配置语法，再注册 systemd 服务启动：

```bash
/usr/local/prometheus/promtool check config /usr/local/prometheus/prometheus.yml
systemctl daemon-reload
systemctl enable prometheus
systemctl start prometheus
```

### 3. Grafana（192.168.9.100）

```bash
tar xf grafana-11.2.0.linux-amd64.tar.gz
mv grafana-v11.2.0 /usr/local/grafana
```

关闭匿名访问，强制登录。`/usr/local/grafana/conf/custom.ini`：

```ini
[auth.anonymous]
enabled = false
```

systemd 服务启动命令显式指定 homepath 与配置文件，确保 custom.ini 生效：

```ini
ExecStart=/usr/local/grafana/bin/grafana server --homepath=/usr/local/grafana --config=/usr/local/grafana/conf/custom.ini
```

首次登录 admin 后修改密码为 `<your-password>`，并验证未登录访问返回 401。

### 4. 数据源与仪表盘

Grafana 中添加 Prometheus 数据源，地址 `http://localhost:9090`，保存并测试连通。仪表盘 Node Monitor 3 包含四个面板，查询语句如下：

| 面板 | PromQL |
|---|---|
| CPU 使用率 | `100 * (1 - avg by (instance) (rate(node_cpu_seconds_total{job="node", mode="idle"}[5m])))` |
| 内存使用率 | `100 * (1 - (node_memory_MemAvailable_bytes{job="node"} / node_memory_MemTotal_bytes{job="node"}))` |
| 磁盘根分区使用率 | `100 * (1 - (node_filesystem_avail_bytes{job="node", mountpoint="/"} / node_filesystem_size_bytes{job="node", mountpoint="/"}))` |
| 在线目标数 | `sum(up{job="node"})` |

CPU、内存、磁盘面板使用 Time series 图表、单位 Percent (0-100)；在线目标数使用 Stat 图表。仪表盘 JSON 已导出至 [configs/grafana/node-monitor-dashboard.json](configs/grafana/node-monitor-dashboard.json)，可直接导入复用。告警规则（目标宕机、磁盘、内存阈值）见 [configs/prometheus/alerts.yml](configs/prometheus/alerts.yml)。

## 验证方法

1. 三台探头指标可达：

```bash
curl http://192.168.9.101:9100/metrics | head
curl http://192.168.9.102:9100/metrics | head
```

2. Prometheus 目标状态：打开 `http://192.168.9.100:9090/targets`，prometheus 组 1 个目标与 node 组 3 个目标均为 UP；Graph 查询 `up{job="node"}` 返回三条值为 1 的序列。
3. Grafana 登录 `http://192.168.9.100:3000`，仪表盘四个面板均有数据，在线目标数为 3，曲线随时间更新。
4. 认证验证：带凭据访问 API 返回 200，未登录访问返回 401，确认密码登录可用且匿名访问已关闭。

```bash
curl -s -o /dev/null -w '%{http_code}\n' -u admin:<your-password> http://127.0.0.1:3000/api/user
curl -s -o /dev/null -w '%{http_code}\n' http://127.0.0.1:3000/api/dashboards/home
```

部署过程中安装包下载与分片传输的终端记录：

![多个镜像源下载失败](images/mirror-sources-failed.jpg)

![分片包和拼包命令](images/download-failed-split-packages.jpg)

## 常见问题与处理

### 安装包下载失败（镜像 403）

CentOS 7 软件源失效，虚拟机访问 GitHub、Grafana 官网的镜像也返回 403 或仅下载到错误页面。处理方式：安装包在外部下载后按 40MB 分片传输至主机，再拼接还原：

```bash
cat graf.part.aa graf.part.ab graf.part.ac graf.part.ad > grafana-11.2.0.linux-amd64.tar.gz
ls -lh grafana-11.2.0.linux-amd64.tar.gz
```

拼接后核对文件大小与原包一致再解压。Node Exporter 包通过 .100 临时 HTTP 服务分发至克隆机，分发完成后关闭临时服务。

### Prometheus 目标 DOWN

分段排查：先在目标主机确认探头服务状态，再从 Prometheus 主机 curl 探头指标端点验证网络与端口；探头正常但抓取失败时，检查 prometheus.yml 中目标地址与防火墙放行情况。

```bash
systemctl status node_exporter
curl http://192.168.9.101:9100/metrics | head
```

配置修改后先执行 promtool 校验再重启，YAML 缩进错误是启动失败的常见原因，日志通过 `journalctl -u prometheus -n 50 --no-pager` 查看。

### Grafana 面板无数据

先在 Prometheus Graph 查询 `up{job="node"}` 判断层级：Prometheus 无数据是抓取层问题，按目标 DOWN 流程处理；Prometheus 有数据而 Grafana 无图，检查数据源连通性测试与面板 PromQL。

### Grafana 密码重置不生效

Grafana 运行期间数据库被服务进程占用，命令行重置无法写入。正确顺序是停服务、重置、再启动，且 `--homepath` 与 `--config` 必须与服务启动参数一致，否则修改的是另一份数据：

```bash
systemctl stop grafana
/usr/local/grafana/bin/grafana cli --homepath=/usr/local/grafana --config=/usr/local/grafana/conf/custom.ini admin reset-admin-password <your-password>
systemctl start grafana
```

重置后先用 API 验证凭据（返回 200）再登录页面。若页面仍提示凭据无效，检查 custom.ini 匿名访问是否关闭，并清理浏览器中该站点的旧会话 Cookie 或使用无痕窗口验证。

## 常用命令速查

| 命令 | 用途 |
|---|---|
| `systemctl status node_exporter` | 查看探头状态 |
| `curl http://127.0.0.1:9100/metrics \| head` | 验证探头指标输出 |
| `/usr/local/prometheus/promtool check config /usr/local/prometheus/prometheus.yml` | 校验 Prometheus 配置 |
| `systemctl restart prometheus` | 重启 Prometheus |
| `journalctl -u prometheus -n 50 --no-pager` | 查看 Prometheus 日志 |
| `systemctl restart grafana` | 重启 Grafana |
| `ss -tlnp \| grep -E '9090\|3000\|9100'` | 查看监控组件端口 |

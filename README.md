# Linux 运维实操项目

尹瑞鹏的 Linux 运维实操记录。全部项目在三台 CentOS 7.9 虚拟机组成的实验环境中实际搭建，并逐项做故障模拟验证；文档记录了部署步骤、验证方法和实际踩过的坑。

> 说明：这是实验环境实操，不是生产环境经验。文中的 192.168.9.x 是实验内网地址，密码均为占位符。

每个项目目录包含实质性交付物（实操使用的脚本、配置文件、SQL、Dockerfile、Ansible playbook、Grafana 仪表盘 JSON）和详细操作文档与实操截图。

## 实验环境

| 节点 | 地址 | 角色 |
| --- | --- | --- |
| www | 192.168.9.100 | 主节点：监控服务端、负载均衡主节点、Docker、Ansible 控制端 |
| web01 | 192.168.9.101 | 克隆节点：Web 后端、数据库/缓存节点 |
| web02 | 192.168.9.102 | 克隆节点：Web 后端、负载均衡备节点 |

环境总览见 [docs/lab-overview.md](docs/lab-overview.md)。

## 项目

### 1. AI 应用与自动化工作流实践

熟练使用 DeepSeek、ChatGPT、豆包、Claude、Muse 等 AI Agent 辅助运维工作：生成与优化 Shell 巡检脚本、辅助编写 Nginx/MySQL 服务配置、结合日志分析故障，人工验证后落地；搭建定时巡检、状态检查与结果汇报的自动化工作流，并沉淀部署与排障文档。

详情：[projects/ai-automation/README.md](projects/ai-automation/README.md)

### 2. 高可用集群实操

MySQL 一主两从 GTID 复制 + MHA 自动故障切换、Redis 6 节点 3 主 3 从集群、Nginx 负载均衡 + Keepalived 虚拟 IP，三层均做故障模拟：停主库自动切换并验证同步、停 Redis 主节点从节点自动升主、停 Keepalived 后 VIP 自动漂移且访问不中断。

详情：[projects/high-availability/README.md](projects/high-availability/README.md)

### 3. 服务器监控平台搭建

Zabbix Server/Agent 三台批量监控 + QQ 邮箱 SMTP 中文邮件报警（报警—恢复闭环实测）；Prometheus + Grafana + Node Exporter 三台指标采集（15 秒抓取）与仪表盘展示。

详情：[projects/monitoring/README.md](projects/monitoring/README.md)

### 4. 容器化与自动化运维实践

Docker 编写 Dockerfile 构建自定义 Nginx 镜像、端口映射与自动重启；Ansible SSH 免密批量管理三台主机，playbook 重复执行验证幂等（第二次 changed=0）。

详情：[projects/docker-ansible/README.md](projects/docker-ansible/README.md)

### 5. 多站点 Web 服务环境搭建

Nginx 双站点虚拟主机（8081/8082、独立日志）、MySQL 双库双账号最小权限隔离（跨库访问被拒实测）与 mysqldump 备份、NFS 共享挂载与开机自动挂载、vsftpd 禁匿名 chroot 文件传输、Shell 巡检脚本。

详情：[projects/multi-site-web/README.md](projects/multi-site-web/README.md)

## 技术栈

CentOS 7、Nginx、Keepalived、MySQL、MHA、Redis、Zabbix、Prometheus、Node Exporter、Grafana、Docker、Ansible、NFS、FTP、Shell、AI Agent 自动化工作流

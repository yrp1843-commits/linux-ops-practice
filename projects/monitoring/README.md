# 服务器监控平台搭建

## 项目描述

搭建两套监控平台对三台 CentOS 7 主机做批量监控。Zabbix：部署 Zabbix Server、Agent 与 Web 前端，三台主机全部接入并套用 Linux 监控模板，配置触发器；配置 QQ 邮箱 SMTP 邮件报警，报警与恢复模板改为中文。Prometheus：部署 Prometheus、Grafana 与 Node Exporter，三台主机均安装 Node Exporter 采集 CPU、内存、磁盘等指标，Prometheus 每 15 秒抓取一次，Grafana 建立仪表盘集中展示主机状态与资源使用情况，相关服务均设置开机自启。

## 项目业绩

1. Zabbix Server、Agent 与 Web 前端部署完成，三台 CentOS 7 主机全部接入监控并套用 Linux 模板，主机状态、触发器可在 Web 前端查看；CentOS 7 原有软件源失效，改用清华 vault 源安装 PHP 7.2 并手动部署前端解决；
2. QQ 邮箱 SMTP 中文邮件报警配置完成：模拟停止一台主机 Agent 后收到中文报警邮件，恢复 Agent 后收到中文恢复邮件，报警—恢复闭环实际验证通过；
3. Prometheus + Grafana + Node Exporter 部署完成，三台主机指标每 15 秒抓取一次，目标全部在线；Grafana 仪表盘可集中查看三台主机的 CPU、内存、磁盘使用情况和在线状态，相关服务均设置开机自启。

## 实质性交付物（实操使用的配置文件）

- [configs/prometheus/prometheus.yml](configs/prometheus/prometheus.yml)：三台 Node Exporter 抓取配置（15 秒）
- [configs/prometheus/alerts.yml](configs/prometheus/alerts.yml)：目标宕机/磁盘/内存告警规则
- [configs/grafana/node-monitor-dashboard.json](configs/grafana/node-monitor-dashboard.json)：Grafana 仪表盘（可导入，CPU/内存/磁盘/在线目标）
- [configs/zabbix/zabbix_agentd.conf](configs/zabbix/zabbix_agentd.conf)：Zabbix Agent 配置
- [configs/systemd/node_exporter.service](configs/systemd/node_exporter.service)：Node Exporter 开机自启单元

## 详细文档

- [Zabbix 三台监控与邮件报警](zabbix.md)
- [Prometheus + Grafana 监控](prometheus-grafana.md)

## 技术栈

Zabbix、Prometheus、Node Exporter、Grafana、SMTP

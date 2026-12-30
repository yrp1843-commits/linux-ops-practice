# Docker 容器部署操作文档

## 1. 概述

Docker 将应用及其运行环境打包为镜像，在任意装有 Docker 的主机上以容器形式运行，解决部署环境不一致、迁移需要重装重配的问题。与虚拟机相比，容器共享宿主机内核，启动快、资源占用低，适合 Web 服务等标准化部署场景。

本文档记录在 CentOS 7 虚拟机上部署 Docker 24.0.7、构建自定义 Nginx 镜像并以容器方式对外提供服务的操作过程。

## 2. 环境与架构

| 项目 | 内容 |
|---|---|
| 宿主机 | CentOS 7.9 虚拟机 192.168.9.100 |
| Docker 版本 | 24.0.7（官方静态包安装） |
| 基础镜像 | nginx:alpine |
| 自定义镜像 | myweb:v1（Dockerfile 构建） |
| 容器 | myweb，端口映射 8088:80，重启策略 unless-stopped |
| 镜像源 | docker.m.daocloud.io、docker.1ms.run |

相关交付物：[docker/Dockerfile](docker/Dockerfile)、[docker/index.html](docker/index.html)。

## 3. 部署与配置

### 3.1 安装 Docker

CentOS 7 官方软件源已停止维护，yum 安装 Docker 容易因源失效失败，因此使用官方静态包安装：

```bash
tar xf docker-24.0.7.tgz
cp docker/* /usr/local/bin/
docker --version
```

### 3.2 配置镜像源

创建 `/etc/docker/daemon.json`：

```json
{
  "registry-mirrors": ["https://docker.m.daocloud.io", "https://docker.1ms.run"]
}
```

修改 daemon.json 后需重启 Docker 服务生效；通过 `docker info` 的 Registry Mirrors 段确认配置已被读取。

### 3.3 配置 systemd 服务

创建 `/etc/systemd/system/docker.service`：

```ini
[Unit]
Description=Docker
After=network.target

[Service]
ExecStart=/usr/local/bin/dockerd
Restart=on-failure

[Install]
WantedBy=multi-user.target
```

加载并启动服务，设置开机自启：

```bash
systemctl daemon-reload
systemctl enable --now docker
systemctl status docker
```

### 3.4 拉取基础镜像

```bash
docker pull nginx:alpine
docker images
```

### 3.5 构建自定义镜像

构建目录 `/root/docker-web/`，包含 Dockerfile 与 index.html，内容与仓库 [docker/](docker/) 一致：

```dockerfile
FROM nginx:alpine
COPY index.html /usr/share/nginx/html/index.html
```

构建镜像：

```bash
cd /root/docker-web
docker build -t myweb:v1 .
docker images
```

### 3.6 启动容器

```bash
docker run -d --name myweb -p 8088:80 --restart unless-stopped myweb:v1
docker ps
```

端口映射 8088:80 表示宿主机 8088 端口转发至容器内 Nginx 的 80 端口；`--restart unless-stopped` 保证宿主机重启或容器异常退出后自动恢复。

## 4. 验证方法

1. 服务状态：`systemctl status docker` 为 active (running)，`docker info` 中 Registry Mirrors 显示配置的两个镜像源。
2. 镜像：`docker images` 中存在 nginx:alpine 与 myweb:v1。
3. 容器：`docker ps` 中 myweb 状态为 Up，PORTS 显示 `0.0.0.0:8088->80/tcp`。
4. 本机访问：宿主机执行 `curl http://127.0.0.1:8088/` 返回自定义页面内容。
5. 外部访问：浏览器打开 http://192.168.9.100:8088/ 显示 Docker OK 页面，`docker logs myweb` 中有对应的 GET 请求记录（状态码 200）。

以上验证均已通过。

## 5. 常见问题与处理

### 5.1 docker pull 拉取镜像失败或超时

原因：默认镜像仓库在境外，网络不通或速度过慢；或 daemon.json 修改后未重启 Docker，镜像源未生效。

处理：确认 daemon.json 已配置国内镜像源，执行 `systemctl restart docker` 后用 `docker info` 核对 Registry Mirrors，再重新拉取。

### 5.2 容器启动后立即退出

现象：`docker ps` 中看不到容器，`docker ps -a` 显示 Exited。

处理：先看 `docker logs myweb` 定位退出原因。常见原因是宿主机端口被占用，用 `ss -tlnp | grep 8088` 确认占用进程，释放端口或更换映射端口；重新运行前先 `docker rm -f myweb` 删除同名旧容器。

### 5.3 更新页面内容后访问仍是旧内容

原因：网页在构建时已打包进镜像，修改宿主机上的 index.html 不会同步到运行中的容器。

处理：修改后重新构建镜像并重建容器：

```bash
docker rm -f myweb
cd /root/docker-web && docker build -t myweb:v1 .
docker run -d --name myweb -p 8088:80 --restart unless-stopped myweb:v1
```

### 5.4 yum 安装 Docker 失败

原因：CentOS 7 已停止维护，多个软件源失效。

处理：改用官方静态包安装（见 3.1），不依赖 yum 源。

## 6. 常用命令速查

| 命令 | 说明 |
|---|---|
| `docker --version` | 查看版本 |
| `docker info` | 查看守护进程信息（含镜像源） |
| `docker pull <镜像>` | 拉取镜像 |
| `docker images` | 查看本地镜像 |
| `docker build -t <名称:标签> .` | 按 Dockerfile 构建镜像 |
| `docker run -d --name <名称> -p <宿主机端口:容器端口> <镜像>` | 后台启动容器 |
| `docker ps` / `docker ps -a` | 查看运行中 / 全部容器 |
| `docker logs <容器>` | 查看容器日志 |
| `docker exec -it <容器> sh` | 进入容器 |
| `docker stop/start/restart <容器>` | 停止 / 启动 / 重启容器 |
| `docker rm -f <容器>` | 强制删除容器 |
| `systemctl restart docker` | 重启 Docker 服务（改 daemon.json 后执行） |

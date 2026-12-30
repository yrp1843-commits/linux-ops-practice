# 容器化与自动化运维实践

## 项目描述

Docker 方面：配置镜像加速源解决拉取慢的问题，编写 Dockerfile 构建自定义 Nginx 镜像，运行容器并做端口映射对外提供 Web 服务，设置容器自动重启策略。Ansible 方面：配置 SSH 免密登录批量管理三台主机，编写 inventory 主机清单与 playbook，实现批量创建用户、下发配置文件、保障 Node Exporter 服务运行，把重复的批量操作改为一条命令执行。

## 项目业绩

1. Docker 配置镜像加速源后可正常拉取镜像，编写 Dockerfile 构建自定义 Nginx 镜像 myweb:v1，容器以 8088:80 端口映射运行，浏览器访问验证正常，并设置自动重启策略；
2. Ansible 配置 SSH 免密登录，三台主机连通性测试全部成功；编写 inventory 清单与 playbook，一条命令批量完成创建 ops 用户、下发 /etc/motd 配置、保障 Node Exporter 服务运行；
3. 同一 playbook 重复执行验证幂等：第一遍执行完成变更，第二遍 changed=0，重复执行不会造成重复变更。

## 实质性交付物（实操使用的代码与配置）

- [docker/Dockerfile](docker/Dockerfile) + [docker/index.html](docker/index.html)：构建 myweb:v1 镜像（`docker build -t myweb:v1 .`，`docker run -d --name myweb --restart unless-stopped -p 8088:80 myweb:v1`）
- [ansible/hosts](ansible/hosts)：三台主机清单
- [ansible/site.yml](ansible/site.yml)：批量建 ops 用户、下发 motd、保障 node_exporter 运行的 playbook（幂等验证 changed=0）
- [ansible/ansible.cfg](ansible/ansible.cfg)：Ansible 配置

## 详细文档

- [Docker 容器](docker.md)
- [Ansible 自动化运维](ansible.md)

## 技术栈

Docker、Ansible、SSH、Shell、Nginx

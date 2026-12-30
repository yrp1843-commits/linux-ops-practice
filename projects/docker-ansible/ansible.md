# Ansible 自动化运维操作文档

## 1. 概述

Ansible 是无代理的自动化运维工具：控制节点通过 SSH 连接被管主机，批量执行配置下发、用户管理、服务保障等任务，被管主机无需安装客户端。任务以 YAML 格式的 playbook 描述，具备幂等性——同一 playbook 重复执行，已达到目标状态的任务不再产生变更，适合批量、重复性的标准化运维操作。

本文档记录在三台 CentOS 7 虚拟机上部署 Ansible 2.9.27 并完成批量基础配置的操作过程。

## 2. 环境与架构

| 项目 | 内容 |
|---|---|
| 控制节点 | 192.168.9.100（Ansible 2.9.27） |
| 被管主机 | 192.168.9.100、192.168.9.101、192.168.9.102（CentOS 7.9） |
| 连接方式 | SSH 免密登录（root） |
| 清单与剧本 | /root/ansible/hosts、/root/ansible/site.yml |

相关交付物：[ansible/hosts](ansible/hosts)、[ansible/site.yml](ansible/site.yml)、[ansible/ansible.cfg](ansible/ansible.cfg)。

## 3. 部署与配置

### 3.1 安装 Ansible

CentOS 7 的 EPEL 源已归档，常规 yum 安装报 404。添加 EPEL 归档源后安装：

```bash
cat > /etc/yum.repos.d/epel-archive.repo <<'EOF'
[epel-archive]
name=EPEL Archive
baseurl=https://archives.fedoraproject.org/pub/archive/epel/7/x86_64/
enabled=1
gpgcheck=0
EOF
yum install -y ansible --enablerepo=epel-archive
ansible --version
```

安装版本为 Ansible 2.9.27。

### 3.2 配置 SSH 免密登录

控制节点生成密钥对并分发公钥至三台被管主机：

```bash
ssh-keygen -t rsa -N "" -f ~/.ssh/id_rsa
ssh-copy-id root@192.168.9.100
ssh-copy-id root@192.168.9.101
ssh-copy-id root@192.168.9.102
ssh root@192.168.9.101 hostname
```

### 3.3 编写主机清单

`/root/ansible/hosts`（仓库版本见 [ansible/hosts](ansible/hosts)）：

```ini
[ops]
192.168.9.100
192.168.9.101
192.168.9.102

[ops:vars]
ansible_user=root
```

清单中可设置 `ansible_ssh_common_args=-o StrictHostKeyChecking=no` 跳过首次连接的主机密钥确认。

### 3.4 连通性检查与临时命令

```bash
cd /root/ansible
ansible -i hosts ops --list-hosts
ansible -i hosts ops -m ping
ansible -i hosts all -a hostname
ansible -i hosts ops -m shell -a 'hostname; uptime'
```

`-m ping` 使用 Ansible 的 ping 模块检测 SSH 连通性与 Python 环境；默认 command 模块不支持管道、分号等 shell 语法，复杂命令使用 shell 模块。

### 3.5 编写 playbook

`/root/ansible/site.yml`（仓库版本见 [ansible/site.yml](ansible/site.yml)），完成三项批量配置：创建 ops 用户、下发 /etc/motd、保障 node_exporter 服务运行并开机自启：

```yaml
---
- name: 批量基础配置
  hosts: ops
  gather_facts: false
  tasks:
    - name: 创建 ops 用户
      user:
        name: ops
        state: present

    - name: 下发 /etc/motd
      copy:
        content: "Authorized access only.\n"
        dest: /etc/motd
        mode: "0644"

    - name: 确保 node_exporter 运行
      service:
        name: node_exporter
        state: started
        enabled: true
```

### 3.6 执行 playbook

```bash
ansible-playbook -i hosts site.yml --syntax-check
ansible-playbook -i hosts site.yml
```

## 4. 验证方法

1. 连通性：`ansible -i hosts ops -m ping` 三台均返回 SUCCESS / pong。
2. 首次执行：PLAY RECAP 中每台 changed=2（新建用户、下发 motd 等实际变更），failed=0。
3. 幂等验证：再次执行同一 playbook，每台 changed=0，证明任务已收敛至目标状态、重复执行无副作用。
4. 结果核查：批量执行 `ansible -i hosts ops -a 'id ops'` 与 `ansible -i hosts ops -a 'cat /etc/motd'`，三台输出一致。

以上验证均已通过。

## 5. 常见问题与处理

### 5.1 yum 安装 Ansible 报 404

原因：CentOS 7 停止维护后 EPEL 源已迁移至归档站点，原地址失效。

处理：添加 EPEL 归档源（见 3.1），或在已失效的源上使用 `--disablerepo` 跳过。

### 5.2 ping 模块返回 UNREACHABLE

原因：SSH 免密未配置成功、被管主机未开机，或主机密钥确认未处理。

处理：先用 `ssh root@<目标IP> hostname` 单独验证 SSH 登录；公钥未分发的重新执行 ssh-copy-id；首次连接确认可通过清单变量 StrictHostKeyChecking=no 跳过。

### 5.3 临时命令带分号或管道执行失败

原因：Ansible 默认 command 模块直接执行命令，不经过 shell，不支持管道、重定向、分号拼接。

处理：改用 shell 模块：`ansible -i hosts ops -m shell -a 'hostname; uptime'`。

### 5.4 playbook 报 YAML 语法错误

原因：YAML 以缩进表示层级，混用 Tab 或缩进层级不一致会导致解析失败。

处理：统一使用空格缩进，执行前先 `ansible-playbook -i hosts site.yml --syntax-check` 做语法检查，报错会指出具体行号。

## 6. 常用命令速查

| 命令 | 说明 |
|---|---|
| `ansible --version` | 查看版本 |
| `ansible -i hosts ops --list-hosts` | 查看清单匹配的主机 |
| `ansible -i hosts ops -m ping` | 连通性检查 |
| `ansible -i hosts all -a <命令>` | 批量执行临时命令 |
| `ansible -i hosts ops -m shell -a '<命令>'` | 批量执行 shell 命令 |
| `ansible-playbook -i hosts site.yml --syntax-check` | playbook 语法检查 |
| `ansible-playbook -i hosts site.yml` | 执行 playbook |
| `ansible-playbook -i hosts site.yml --check` | 预演模式，只报告不变更 |
| `ansible -i hosts ops -m setup` | 收集被管主机系统信息 |

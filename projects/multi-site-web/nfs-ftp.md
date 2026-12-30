# NFS 共享与 FTP 文件传输

## 概述

多台应用服务器需要共享同一份文件时（用户上传、共享配置、备份目录），NFS 将一台服务器的目录通过网络共享，客户端挂载后以本地目录方式读写，各节点看到的是同一份数据，避免文件只存在于单节点导致的不一致。

FTP 面向账号化文件传输：为外部人员或业务系统开通独立账号上传下载文件，并通过 chroot 将账号锁定在自身家目录内，禁止访问服务器其他目录，同时关闭匿名登录。

本文记录 NFS 共享目录的服务端配置、客户端挂载与开机自动挂载，以及 vsftpd 的安全配置。

## 环境与架构

| 项目 | 说明 |
|---|---|
| 操作系统 | CentOS 7.9 |
| 文件服务器 | 192.168.9.100，共享目录 `/data/nfs` |
| 客户端 | web01（192.168.9.101），挂载点 `/mnt/nfs` |
| 共享范围 | 192.168.9.0/24 |
| FTP 服务 | vsftpd，账号 `ftpuser`，chroot 锁定家目录 |

```text
192.168.9.100                      192.168.9.101 (web01)
┌──────────────────┐               ┌──────────────────┐
│ /data/nfs        │ ←─ NFS 挂载 ─ │ /mnt/nfs         │
│ vsftpd           │ ←─ FTP 登录 ─ │ 上传 / 下载       │
│ /home/ftpuser    │               │                  │
└──────────────────┘               └──────────────────┘
```

配置文件见仓库内交付物：

- [configs/nfs/exports](configs/nfs/exports)
- [configs/nfs/fstab-entry.txt](configs/nfs/fstab-entry.txt)
- [configs/ftp/vsftpd.conf](configs/ftp/vsftpd.conf)

## 部署与配置

### 1. NFS 服务端（192.168.9.100）

创建共享目录并写入共享规则 `/etc/exports`：

```bash
mkdir -p /data/nfs
echo "/data/nfs 192.168.9.0/24(rw,sync,no_root_squash)" >> /etc/exports
```

规则说明：`rw` 允许读写，`sync` 同步写入，`no_root_squash` 保留客户端 root 的文件属主映射（仅适用于受控内网环境，生产环境应按需收紧）。

启动服务并加载规则：

```bash
systemctl enable rpcbind nfs-server
systemctl restart rpcbind nfs-server
exportfs -rav
exportfs -v
```

### 2. NFS 客户端（web01）

```bash
mkdir -p /mnt/nfs
mount -t nfs 192.168.9.100:/data/nfs /mnt/nfs
df -h | grep nfs
```

### 3. 开机自动挂载

将挂载写入客户端 `/etc/fstab`，写入前备份原文件：

```bash
cp /etc/fstab /etc/fstab.bak
echo "192.168.9.100:/data/nfs /mnt/nfs nfs defaults 0 0" >> /etc/fstab
tail -1 /etc/fstab
mount -a
```

`mount -a` 按 fstab 全部挂载，用于在重启前验证配置正确，避免 fstab 错误导致开机挂载失败。

### 4. vsftpd 安装与配置（192.168.9.100）

CentOS 7 官方源失效，vsftpd 从华为云镜像下载 rpm 手动安装：

```bash
rpm -ivh vsftpd-*.rpm
```

`/etc/vsftpd/vsftpd.conf` 关键配置：

```ini
anonymous_enable=NO
local_enable=YES
write_enable=YES
chroot_local_user=YES
allow_writeable_chroot=YES
```

- `anonymous_enable=NO`：禁止匿名登录；
- `chroot_local_user=YES`：账号锁定在家目录内；
- `allow_writeable_chroot=YES`：允许被锁定的家目录可写，缺失时 vsftpd 会拒绝登录。

### 5. FTP 账号

账号使用 nologin shell，仅允许 FTP 传输，不可登录系统：

```bash
useradd -s /sbin/nologin ftpuser
passwd ftpuser
echo "/sbin/nologin" >> /etc/shells
systemctl enable vsftpd
systemctl restart vsftpd
```

`/etc/shells` 追加 nologin 是必需步骤，原因见常见问题。

## 验证方法

1. NFS 双向读写一致：web01 在 `/mnt/nfs` 写入文件，服务端 `/data/nfs` 可见；反向同样成立。

```bash
# web01
echo "nfs test" > /mnt/nfs/test.txt
# 192.168.9.100
cat /data/nfs/test.txt
```

2. 自动挂载配置正确：`tail -1 /etc/fstab` 为完整的 NFS 挂载行，`mount -a` 无报错，`df -h` 显示 `192.168.9.100:/data/nfs` 挂载于 `/mnt/nfs`。
3. FTP 传输与隔离：web01 以 ftpuser 登录，put 上传、get 下载成功；服务端 `/home/ftpuser/` 可见上传文件；FTP 会话内无法切换到家目录之外；匿名登录被拒绝。

## 常见问题与处理

### yum 安装 vsftpd 失败

CentOS 7 官方源下线导致下载 404。处理方式：切换清华 vault 等归档源后 yum 安装，或从华为云镜像下载 rpm 手动 `rpm -ivh` 安装，本环境采用后者。

### FTP 账号密码正确但登录失败（530 Login incorrect）

`ftpuser` 的 shell 为 `/sbin/nologin`，vsftpd 会校验账号 shell 是否在 `/etc/shells` 名单内，不在名单内直接拒绝登录且不说明原因。处理：将 `/sbin/nologin` 追加到 `/etc/shells` 并重启 vsftpd。排查此类问题时，认证通过仍被拒应检查服务自身的附加校验，而不是反复重置密码。

### NFS 挂载长时间无响应

mount 默认持续重试，服务端不可达时表现为挂载卡住。按顺序排查：客户端与服务端网络连通性、服务端 `exportfs -v` 共享规则是否生效、`systemctl status rpcbind nfs-server` 服务状态。卡住的 mount 先中断，修复后再挂载。

### fstab 配置错误导致开机异常

fstab 中存在残缺或错误挂载项时，开机挂载失败可能进入救援模式。预防措施：修改前备份，写入后检查尾行完整性，并执行 `mount -a` 实测通过后再重启。

### exports 存在模板残留行

配置文件自带示例行与实际规则混杂时，先通读 `/etc/exports` 全文，清理无关行后执行 `exportfs -rav` 重新加载，避免共享范围超出预期。

## 常用命令速查

| 命令 | 用途 |
|---|---|
| `exportfs -rav` | 重新加载并显示 NFS 共享规则 |
| `exportfs -v` | 查看当前共享 |
| `mount -t nfs 192.168.9.100:/data/nfs /mnt/nfs` | 挂载 NFS 共享 |
| `umount /mnt/nfs` | 卸载挂载 |
| `df -h \| grep nfs` | 查看 NFS 挂载状态 |
| `mount -a` | 按 fstab 挂载（重启前验证） |
| `systemctl restart rpcbind nfs-server` | 重启 NFS 服务 |
| `systemctl restart vsftpd` | 重启 FTP 服务 |
| `grep -E 'anonymous_enable\|chroot' /etc/vsftpd/vsftpd.conf` | 核对 FTP 安全配置 |
| `rpm -ivh <package>.rpm` | 手动安装 rpm 包 |

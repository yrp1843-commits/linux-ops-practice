# 多站点 Web 服务环境搭建

## 项目描述

在 CentOS 7 上搭建多站点 Web 服务环境：Nginx 配置双站点虚拟主机，两个站点使用不同端口并分别记录独立的访问日志与错误日志，便于按站点排查问题；MySQL 创建双数据库、双账号，按最小权限原则只授予各账号本库权限；编写 mysqldump 备份。文件服务方面：配置 NFS 共享目录，客户端挂载后验证读写并写入 fstab 实现开机自动挂载；部署 vsftpd FTP 服务，禁止匿名登录并开启 chroot 锁定用户家目录，验证文件上传下载。另编写 Shell 巡检脚本查看系统运行状态。

## 项目业绩

1. Nginx 双站点虚拟主机搭建完成：site1 使用 8081 端口、site2 使用 8082 端口，curl 分别访问均返回对应站点内容，两个站点的访问日志与错误日志分别记录在 /var/log/nginx/ 下，可按站点独立排查问题；
2. MySQL 双库双账号最小权限隔离完成：site1db、site2db 两个数据库分别由 site1_user、site2_user 管理，各账号只能操作本库；实测 site1_user 在本库建表、插入数据成功，访问 site2db 被 MySQL 以 ERROR 1044 拒绝，权限隔离验证有效；使用 mysqldump 完成数据库备份并保存到 /root/backup/；
3. NFS 文件共享搭建完成：服务端共享 /data/nfs 目录，客户端 web01 挂载到 /mnt/nfs，双向读写验证通过，并写入 fstab 实现开机自动挂载；
4. vsftpd FTP 服务搭建完成：yum 源失效时改从镜像站下载 rpm 包安装；创建专用 FTP 账号、禁止匿名登录、开启 chroot 锁定家目录，客户端上传、下载文件验证通过；排查并解决 nologin 用户需加入 /etc/shells 才能登录 FTP 的问题；
5. 编写 Shell 巡检脚本并实际跑通，可查看系统运行状态。

## 实质性交付物（实操使用的配置文件与脚本）

- [configs/nginx/site1.conf](configs/nginx/site1.conf) / [site2.conf](configs/nginx/site2.conf)：双站点虚拟主机（8081/8082、独立日志）
- [configs/mysql/init-databases.sql](configs/mysql/init-databases.sql)：双库双账号最小权限初始化 SQL
- [scripts/mysql-backup.sh](scripts/mysql-backup.sh)：mysqldump 双库备份脚本（保留 7 天）
- [configs/nfs/exports](configs/nfs/exports) + [fstab-entry.txt](configs/nfs/fstab-entry.txt)：NFS 共享与开机自动挂载
- [configs/ftp/vsftpd.conf](configs/ftp/vsftpd.conf)：vsftpd 禁匿名 chroot 配置

## 详细文档

- [巡检脚本与 Nginx 多站点](nginx-multi-site.md)
- [MySQL 多库多账号与备份](mysql-multi-db.md)
- [NFS 共享与 FTP 文件传输](nfs-ftp.md)

## 技术栈

CentOS 7、Nginx、MySQL、NFS、FTP、Shell

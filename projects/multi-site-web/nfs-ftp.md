# 03 · NFS 共享与 FTP 文件传输

> 环境：CentOS 7.9，原机 192.168.9.100 当文件服务器，web01 是 192.168.9.101，FinalShell root 登录。
> 这一篇做：①NFS 把原机的文件夹共享给 web01；②FTP 开一个只能传文件、不能乱翻服务器的账号。
> **操作方式说明**：本文按纯手动操作写——每步写清在哪台机器、用 vim 打开哪个文件、加哪一行、怎么保存。文末附 echo 一键版对照，主体是手动版。

## 这个技术是干什么的，为什么要用它

先说 **NFS**。想象公司里有三台网站服务器，用户上传的图片存在其中一台上，另外两台就看不到这张图片，网站就会出现「一会儿有图一会儿没图」。解决办法是把图片放在一个**共享文件夹**里，三台机器都挂上这个文件夹，看到的是同一份文件。NFS（Network File System，网络文件系统）就是干这个的：把一台机器的文件夹通过网络共享出去，其他机器「挂载」之后，就像用自己本地文件夹一样读写，完全感觉不到文件其实在另一台机器上。真实场景里，用户上传文件、共享配置、备份目录，常用 NFS。

再说 **FTP**。它是老牌的文件传输协议，作用是让人（或程序）通过账号密码往服务器上传、下载文件。真实场景：给客户开通一个账号让他传资料、网站更新时上传文件、不同部门之间交换大文件。和 NFS 的区别是：NFS 是机器和机器之间共享文件夹（对用户透明），FTP 是人登录进去手动传文件（有账号、有权限控制）。我们这次配的 FTP 有个关键安全设置：账号被**锁定在自己家目录**里（chroot），传文件可以，但翻不了服务器的其他目录，防止有人拿 FTP 账号窥探系统文件。

## 我们要做成什么样

```text
原机 192.168.9.100                          web01 192.168.9.101
┌─────────────────────┐                    ┌─────────────────────┐
│ /data/nfs（共享目录）│ ←── NFS 挂载 ────  │ /mnt/nfs            │
│                     │    同一份文件       │ 在这里写文件，       │
│ vsftpd 服务          │ ←── FTP 登录 ────  │ 原机那边立刻能看到   │
│ ftpuser 家目录       │    上传/下载        │                     │
└─────────────────────┘                    └─────────────────────┘
```

目标清单：

1. web01 在 /mnt/nfs 写的文件，原机 /data/nfs 里能看到（反过来也一样）。
2. web01 重启后挂载自动恢复（写进 fstab）。
3. ftpuser 能登录 FTP 上传下载，但出不了自己家目录，匿名用户登不进来。

## 准备工作

1. 两台机器都开机，FinalShell 分别连上 .100 和 .101，root 登录。
2. 确认两台能互相 ping 通（在 web01 上敲）：

```bash
ping -c 3 192.168.9.100
```

- `ping`：测网络通不通。`-c 3` 是只发 3 个包就停（不加会一直刷屏，按 Ctrl+C 停）。
- 正常看到：3 次回复，`0% packet loss`（丢包率 0）。

## 一步步做

### 第一部分：NFS 共享

#### 第 1 步：原机建共享目录

在原机 .100 上敲。这一步干什么：准备一个要共享出去的文件夹。

```bash
mkdir -p /data/nfs
chmod 777 /data/nfs
```

- `mkdir -p`：建文件夹（上一篇讲过）。
- `chmod 777`：把文件夹权限开到最大（所有人可读可写可进）。练习环境图省事这么做；**真实生产不能 777**，要按用户和组精确授权。先理解原理，规范以后再补。
- 正常看到：没报错。

#### 第 2 步：原机手动写共享规则

**在哪台机器**：原机 .100。
这一步干什么：打开 NFS 共享规则文件，手动加一行，告诉系统「/data/nfs 这个文件夹，允许 192.168.9 网段的机器读写」。

```bash
vim /etc/exports
```

- 打开后先看文件里原来有什么：可能有几行以 `#` 开头的注释（# 开头是说明文字，不生效），也可能有旧的模板行（我们实操时就发现过残留行，见最后问题 6）。旧行如果不是你加的，先在行首加 `#` 把它注释掉，避免干扰。
- 按 `G` 跳到文件最后一行，再按 `o`（小写 o）在下面新开一行并进入输入模式，敲入这一行：

```text
/data/nfs 192.168.9.0/24(rw,sync,no_root_squash)
```

- 敲完按 `Esc`，输入 `:wq` 回车保存退出。
- 保存后检查一遍：`cat /etc/exports`，确认你加的那行完整、没有多余空格。

逐段解释这一行：

- `/etc/exports`：NFS 的共享规则文件，一行一条规则。
- `/data/nfs`：共享哪个文件夹。
- `192.168.9.0/24`：允许谁访问。`/24` 表示前三段相同的所有 IP，也就是 192.168.9.1 到 192.168.9.254 整个网段，我们三台机器都在里面。
- 括号里是选项，逗号分隔、不能有空格：
  - `rw`：可读可写（read/write）。只读是 `ro`。
  - `sync`：数据同步写入硬盘才算完成，慢一点但安全。
  - `no_root_squash`：对方机器的 root 写文件时，在这边也按 root 身份算。练习环境方便；生产环境一般不开（安全原因）。

#### 第 3 步：让共享规则生效并启动服务

```bash
exportfs -rav
systemctl enable rpcbind nfs-server
systemctl restart rpcbind nfs-server
```

- `exportfs -rav`：重新加载共享规则并打印出来。`-r` 重新导出，`-a` 全部，`-v` 显示详情。
- `rpcbind` 和 `nfs-server`：NFS 需要的两个服务，rpcbind 是「前台接待」，负责告诉客户端 NFS 服务在哪；nfs-server 是真正干活的。两个都要起。
- `enable` 是开机自启，`restart` 是现在就重启生效。
- 正常看到：`exportfs -rav` 打印出 `/data/nfs 192.168.9.0/24` 这一行。

#### 第 4 步：web01 挂载共享目录

切到 web01（.101）上敲。这一步干什么：把原机的共享文件夹「挂」到 web01 的 /mnt/nfs 上，之后访问 /mnt/nfs 就是访问原机的 /data/nfs。

```bash
mkdir -p /mnt/nfs
mount -t nfs 192.168.9.100:/data/nfs /mnt/nfs
```

- `mkdir -p /mnt/nfs`：先建一个空文件夹当「挂载点」。/mnt 是 Linux 习惯放临时挂载的目录。
- `mount`：挂载命令。`-t nfs` 指定类型是 NFS。
- `192.168.9.100:/data/nfs`：远程共享的位置，格式是「服务器IP:共享路径」，中间是冒号。
- `/mnt/nfs`：挂到本机哪个文件夹。
- 正常看到：没报错，立刻回到提示符。挂载卡住不动的排查见最后。

#### 第 5 步：验证两边是同一份文件

还在 web01 上：

```bash
echo "hello from web01" > /mnt/nfs/test.txt
cat /mnt/nfs/test.txt
```

- `cat 文件`：把文件内容打印到屏幕。
- 正常看到：`hello from web01`。
- 再回原机 .100 敲 `cat /data/nfs/test.txt`，看到同一行，就证明两边是同一份文件，NFS 通了。

#### 第 6 步：开机自动挂载（手动改 fstab）

**在哪台机器**：web01（.101）。
这一步干什么：手动 mount 的挂载，机器一重启就没了。把挂载手动写进 `/etc/fstab`（开机自动挂载清单），重启后自动挂上。

先备份一份再改（改系统文件前的保命习惯，通用做法）：

```bash
cp /etc/fstab /etc/fstab.bak
vim /etc/fstab
```

- 打开后能看到原来已有的几行（系统盘的挂载），**这些行一个字都不要动**，动错了开机进不去。
- 按 `G` 跳到最后一行，按 `o` 新开一行，敲入：

```text
192.168.9.100:/data/nfs /mnt/nfs nfs defaults 0 0
```

- `Esc`，输入 `:wq` 回车保存退出。
- 保存后立刻检查：`tail -1 /etc/fstab` 看最后一行是不是你加的、完整无缺。

这一行六段，空格分隔：

- 第 1 段 `192.168.9.100:/data/nfs`：挂什么（远程共享）。
- 第 2 段 `/mnt/nfs`：挂到哪。
- 第 3 段 `nfs`：文件系统类型。
- 第 4 段 `defaults`：默认选项。
- 第 5、6 段 `0 0`：不备份、不开机检查（NFS 固定写 0 0）。
- **警告**：fstab 写错会导致开机卡住进不去系统。写完务必检查最后一行完整无误：`tail -1 /etc/fstab`（`tail -1` 是看文件最后一行）。我们实操时也专门复查过 fstab 尾行。更稳妥的通用做法是写完先 `mount -a` 测试一遍（按 fstab 全部挂载），没报错再放心重启。

### 第二部分：FTP 文件传输

#### 第 7 步：原机安装 vsftpd

vsftpd 是 Linux 上最常用的 FTP 服务软件。在原机 .100 上：

```bash
yum install -y vsftpd
```

- `yum install -y`：装软件，`-y` 是所有询问都答 yes，不用守着按确认。
- **我们实操时 yum 源失效装不上**，是从华为云镜像下载 vsftpd 的 rpm 包，手动装的（通用做法）：

```bash
rpm -ivh vsftpd-版本号.rpm
```

- `rpm -ivh 包文件`：手动安装 rpm 包。`-i` 安装，`-v` 显示过程，`-h` 显示进度条。

#### 第 8 步：手动改 vsftpd 配置（关匿名、锁家目录）

**在哪台机器**：原机 .100。先备份再打开配置文件：

```bash
cp /etc/vsftpd/vsftpd.conf /etc/vsftpd/vsftpd.conf.bak
vim /etc/vsftpd/vsftpd.conf
```

打开后逐项找下面这几行，**原来是什么、改成什么**对照着改：

- 找 `anonymous_enable=` 这一行：原来可能是 `anonymous_enable=YES`，改成 `anonymous_enable=NO`。找不到就按 `G` 到文件末尾、`o` 新开一行加上。
- 找 `local_enable=`：改成 `local_enable=YES`（原来通常就是 YES，确认即可）。
- 找 `write_enable=`：改成 `write_enable=YES`。注意它前面如果有 `#` 号（被注释掉了），把 `#` 删掉才生效。
- `chroot_local_user=YES` 和 `allow_writeable_chroot=YES` 这两行原来一般没有，按 `G` 到末尾、`o` 新开一行逐行加上。

在 vim 里找文字的方法：按 `Esc` 回到命令模式，输入 `/anonymous_enable` 回车，光标会跳到那一行；按 `n` 跳到下一处。改的时候按 `i` 进入输入模式，改完 `Esc`。全部改完后输入 `:wq` 回车保存退出。

最终这几行应该是：

```ini
anonymous_enable=NO
local_enable=YES
write_enable=YES
chroot_local_user=YES
allow_writeable_chroot=YES
```

逐行解释：

- `anonymous_enable=NO`：禁止匿名登录。不关的话，任何人不用账号就能连进来，非常危险。
- `local_enable=YES`：允许用系统账号登录（我们建的 ftpuser 就是系统账号）。
- `write_enable=YES`：允许上传和删除。不开就只能下载。
- `chroot_local_user=YES`：把用户锁定在自己家目录里，他看到的「根目录」就是家目录，出不去。这是 FTP 安全的核心设置。
- `allow_writeable_chroot=YES`：允许被锁定的家目录可写。不加这行，vsftpd 会因为「家目录可写」拒绝登录（它怕用户改动目录结构），这是个常见坑。

改完保存后，用 grep 快速核对这几行都在且值正确：

```bash
grep -E 'anonymous_enable|local_enable|write_enable|chroot' /etc/vsftpd/vsftpd.conf
```

- 正常看到上面五行，值和要求一致。注意带 `#` 开头的行是注释、不生效，grep 结果里如果某行以 # 开头，说明还没真正改好。

#### 第 9 步：建 ftpuser 账号（本篇最大坑在这里）

先建账号、设密码（原机 .100）：

```bash
useradd -s /sbin/nologin ftpuser
passwd ftpuser
```

然后**手动**把 /sbin/nologin 加进合法 shell 名单：

```bash
vim /etc/shells
```

打开后能看到原来已有的几行，比如 `/bin/sh`、`/bin/bash` 等。按 `G` 到最后一行，按 `o` 新开一行，敲入：

```text
/sbin/nologin
```

`Esc`，输入 `:wq` 回车保存退出。再 `cat /etc/shells` 检查最后一行确实加上了。

最后启动服务：

```bash
systemctl enable vsftpd
systemctl restart vsftpd
```

- `useradd -s /sbin/nologin ftpuser`：建账号 ftpuser。`-s` 指定它的 shell（登录后用的命令行程序）。`/sbin/nologin` 是一个特殊 shell，意思是「不许登录系统敲命令」——这个账号只用来传文件，不能 ssh 进服务器，安全。
- `passwd ftpuser`：给它设密码，按提示输两遍（输的时候不显示）。
- **手动往 /etc/shells 加 `/sbin/nologin` 这一步是本篇最大坑。** vsftpd 登录时会检查：这个账号的 shell 在不在 `/etc/shells`（合法 shell 名单）里。不在就拒绝登录，**密码对也登不上**，报错还不告诉你原因。我们实操就卡在这里。把 `/sbin/nologin` 加进名单，问题解决。
- 最后两行：vsftpd 开机自启 + 重启生效。

#### 第 10 步：web01 验证上传下载

在 web01 上装 ftp 客户端并连接：

```bash
yum install -y ftp
ftp 192.168.9.100
```

- 按提示输用户名 `ftpuser` 和密码，看到 `230 Login successful` 就是登进去了。
- 进去后是 ftp 自己的命令界面，常用命令：

```text
ls              看服务器上有什么文件
put 本地文件     上传
get 远程文件     下载
bye             退出
```

- 验证方法：先在 web01 建个文件 `echo test > /tmp/up.txt`，ftp 里 `put /tmp/up.txt` 上传；回原机看 ftpuser 家目录（/home/ftpuser/）里有没有 up.txt。再 `get` 一个文件下来确认能下载。
- 顺便验证锁定：ftp 里敲 `cd /etc`，应该进不去或者看到的不是系统的 /etc，说明 chroot 生效。

## 怎么验证做成功了

1. **NFS**：web01 写 /mnt/nfs/test.txt，原机 cat /data/nfs/test.txt 内容一致；反过来原机写、web01 读也一致。
2. **自动挂载**：web01 上 `tail -1 /etc/fstab` 最后一行是 NFS 那行且完整；`df -h` 能看到一行 192.168.9.100:/data/nfs 挂在 /mnt/nfs。
3. **FTP**：web01 用 ftpuser 能登录、能 put 上传、能 get 下载；原机 /home/ftpuser/ 里能看到上传的文件；ftp 里出不了家目录；不输账号的匿名登录被拒绝。

## 遇到的问题和怎么解决的

> 说明：这一篇是 2026-12-28 晚做的，当晚终端截图没有保存（截图目录只剩 12-29 的），以下用文字写清现象，注明截图缺失。

### 问题 1：yum 装 vsftpd 失败（源失效）

- 现象：`yum install -y vsftpd` 下载 404 或超时。（截图缺失）
- 原因：CentOS 7 官方源下线，默认源失效（和 01 篇同一个坑）。
- 解决：我们是从华为云镜像下载 vsftpd 的 rpm 包，`rpm -ivh` 手动安装的。或者换清华 vault 等归档源再 yum 装。

### 问题 2：FTP 密码明明对，就是登录失败（最大坑）

- 现象：ftpuser 密码输对了，服务器回 530 Login incorrect。（截图缺失）
- 原因：ftpuser 的 shell 是 /sbin/nologin，而 vsftpd 会检查 shell 是否在 /etc/shells 名单里，不在就拒绝，且不说明原因。
- 解决：`vim /etc/shells`，按 `G` 到末尾、`o` 新开一行加上 `/sbin/nologin`，`Esc` 后 `:wq` 保存，再 `systemctl restart vsftpd`。

- 排查思路值得记住：账号密码对却登不上，先想「是不是还有别的检查在拦」，而不是反复改密码。

### 问题 3：FTP 密码里有 @，拼网址用不了

- 现象：用 `ftp://ftpuser:<your-password>@192.168.9.100` 这种网址形式连接失败。（截图缺失）
- 原因：网址格式里 `@` 是分隔「账号密码」和「服务器地址」的符号，密码里再出现 @，解析就乱了。
- 解决：练习账号密码别用 @；或者不用网址形式，用 ftp 命令交互登录（第 10 步那样），密码里有 @ 也没事。

### 问题 4：NFS 挂载卡住不动

- 现象：`mount -t nfs ...` 敲完长时间没反应。（通用坑）
- 原因：多半是原机 NFS 服务没起、共享规则没生效，或者网络不通。mount 默认会一直重试，所以看起来像卡死。
- 解决：按顺序查：①web01 ping 原机通不通；②原机 `exportfs -v` 看共享规则在不在；③原机 `systemctl status rpcbind nfs-server` 看服务活没活。卡住的 mount 先 Ctrl+C 中断，修好再挂。

### 问题 5：fstab 写错，开机卡住

- 现象：重启后卡在开机界面或进救援模式。（通用坑，我们实操时专门复查 fstab 尾行防这个）
- 原因：fstab 里有残缺行或写错的挂载项，开机时挂载失败。
- 解决：预防为主——写完 fstab 先 `tail -1 /etc/fstab` 检查最后一行，再 `mount -a` 实测一遍，没报错才重启。真卡住了进救援模式改 fstab，把错行删掉。

### 问题 6：exports 里有模板残留行

- 现象：/etc/exports 里除了我们加的规则，还有旧的示例行。（实操时发现的待清理项）
- 原因：配置文件自带的模板内容。
- 解决：`cat /etc/exports` 通读一遍，注释掉或删掉不认识的旧行，只留自己加的规则，再 `exportfs -rav` 重新加载。配置文件改之前先通读，是好习惯。

## 面试怎么讲

「NFS 我把原机的 /data/nfs 共享给整个网段，web01 挂载到 /mnt/nfs 并写进 fstab 开机自动挂，两边读写同一份文件验证通过。FTP 用 vsftpd，关了匿名登录，账号用 nologin shell 只让传文件不能 ssh，再用 chroot 把它锁在家目录里。这里踩过一个坑：nologin 不在 /etc/shells 名单里 vsftpd 会拒绝登录，密码对也登不上，把它加进名单才解决。yum 源失效时 vsftpd 是从华为云镜像下 rpm 包手动装的。」

## 附：echo 一键版（对照，手动做熟后再看）

手动往文件加一行，也可以用 echo 追加代替，效果一样：

```bash
echo "/data/nfs 192.168.9.0/24(rw,sync,no_root_squash)" >> /etc/exports
echo "192.168.9.100:/data/nfs /mnt/nfs nfs defaults 0 0" >> /etc/fstab
echo "/sbin/nologin" >> /etc/shells
```

`echo "内容" >> 文件` 是把内容追加到文件末尾（两个 `>` 是追加，一个 `>` 是覆盖，千万别写错，覆盖 fstab 会出大事）。手动版的好处是能亲眼看到文件里原来有什么，不会盲目追加。

## 常用命令速查表

| 命令 | 干什么 |
|---|---|
| `echo "/data/nfs 192.168.9.0/24(rw,sync,no_root_squash)" >> /etc/exports` | 写 NFS 共享规则 |
| `exportfs -rav` | 重新加载并查看共享 |
| `exportfs -v` | 看当前共享了什么 |
| `mount -t nfs 服务器IP:共享路径 本地目录` | 挂载 NFS |
| `df -h` | 看挂载情况（含 NFS） |
| `tail -1 /etc/fstab` | 检查自动挂载最后一行 |
| `mount -a` | 按 fstab 全部挂载（重启前实测） |
| `useradd -s /sbin/nologin ftpuser` | 建只能传文件的账号 |
| `vim /etc/shells` 加一行 /sbin/nologin | 解决 FTP 登不上（大坑） |
| `systemctl restart vsftpd` | 重启 FTP 服务 |
| `ftp 服务器IP` | 连接 FTP（put 上传 / get 下载 / bye 退出） |
| `rpm -ivh 包.rpm` | 手动装 rpm 包 |

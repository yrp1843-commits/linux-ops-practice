# 01 · 巡检脚本与 Nginx 多站点

> 环境：CentOS 7.9 虚拟机，原机 192.168.9.100，FinalShell 用 root 登录。
> 这一篇做的两件事：①写一个一键巡检脚本；②在一台机器上用 Nginx 同时跑两个网站。
> **操作方式说明**：本文按纯手动操作写——你自己坐在电脑前，在 FinalShell 里一台台敲。每个文件都用 vim 手动打开编辑，写清改哪几行、怎么保存退出。文末附脚本一键版作对照，但主体是手动版，照着手动做一遍才记得住。

## 这个技术是干什么的，为什么要用它

**巡检脚本**，说白了就是把你每天要敲的检查命令提前写进一个文件。好比医生查房有一张固定清单：体温、血压、心跳挨个量。运维查服务器也一样：负载高不高、内存满没满、磁盘剩多少、关键服务还活着没。手动一条条敲，又慢又容易漏；写成脚本后敲一条命令，全部结果一起出来。真实工作里，巡检脚本还会挂到定时任务上，每天自动跑、自动把结果发到邮箱或群里，出问题提前发现，而不是等用户打电话说网站打不开了才知道。

**Nginx** 是目前最常用的网站服务器软件，作用是「接待员」：用户在浏览器输入网址，请求先到 Nginx，它再把对应的网页文件发回去。为什么一台机器要跑多个站点？因为小公司常常只有一台服务器，却要放官网、商城、管理后台好几个网站。买三台服务器太贵，用 Nginx 的「多站点」功能，一台机器就能同时接待好几个网站，互不干扰。这在真实项目里叫虚拟主机（Virtual Host），是运维的基本功。

我们这次用**不同端口**区分两个站点：8081 端口是 site1，8082 端口是 site2。真实上线时一般用不同域名区分（比如 www 和 shop 两个域名），原理完全一样，只是判断依据从端口换成域名。

## 我们要做成什么样

```text
你的电脑浏览器
   │
   ├─ 打开 http://192.168.9.100:8081/  →  Nginx  →  /data/www/site1/index.html（显示 site1 OK）
   │
   └─ 打开 http://192.168.9.100:8082/  →  Nginx  →  /data/www/site2/index.html（显示 site2 OK）

/root/patrol.sh  →  一条命令输出：时间、负载、内存、磁盘、服务状态
```

目标清单：

1. `/root/patrol.sh` 能运行，一次打印全部巡检结果。
2. 两个站点都能在浏览器打开，显示各自内容。
3. 两个站点的访问日志分开写在不同文件里（出问题能分清是哪个站的流量）。

## 准备工作

1. 虚拟机开机，FinalShell 连上 192.168.9.100，root 登录。
2. 确认 Nginx 已安装（我们装的是 1.25）：

```bash
nginx -v
```

- `nginx`：Nginx 程序本身。
- `-v`：只显示版本号，不启动。
- 正常看到：`nginx version: nginx/1.25.x`。如果报 `command not found`，说明没装，先 `yum install -y nginx`（yum 源失效的问题见本文最后）。

## 一步步做

### 第一部分：巡检脚本

#### 第 1 步：手动创建巡检脚本文件

**在哪台机器**：原机 .100 的 FinalShell 窗口。
这一步干什么：用 vim 新建一个文件 `/root/patrol.sh`，把巡检命令一行行敲进去。

先打开编辑器：

```bash
vim /root/patrol.sh
```

- `vim 文件路径`：用 vim 打开文件。文件不存在时 vim 会新建一个空文件，屏幕左下角会显示文件名和 `[New File]`（新文件）。
- 进去后先按一下键盘上的 `i` 键，左下角出现 `-- INSERT --`，这时才能打字输入（vim 默认是命令模式，直接打字是没反应的，新手最容易卡在这）。
- 然后把下面这段内容逐行敲进去（也可以复制粘贴，但建议手敲一遍）：

```bash
#!/bin/bash
echo "===== 时间 ====="
date
echo "===== CPU 负载 ====="
uptime
echo "===== 内存 ====="
free -h
echo "===== 磁盘 ====="
df -h
echo "===== 关键服务 ====="
systemctl is-active nginx
systemctl is-active sshd
```

敲完后保存退出：先按 `Esc` 键（左下角的 INSERT 消失，回到命令模式），再输入 `:wq` 然后回车。`:w` 是保存，`:q` 是退出，合起来就是保存并退出。回到命令提示符说明保存成功。

逐行解释脚本内容：

- `#!/bin/bash`：脚本第一行固定写法，告诉系统「这个文件用 bash 来执行」。
- `echo "====="`：在屏幕上打印一行字，当分隔标题用，不然一堆结果挤在一起看不清哪段是哪段。
- `date`：显示当前时间。巡检先看时间，是为了确认机器时间准不准（时间不准会影响日志、证书、定时任务）。
- `uptime`：显示机器运行了多久、CPU 负载（load average 后面三个数字）。数字大约等于 CPU 核数就是满负荷，远超核数就是忙不过来了。
- `free -h`：看内存。`-h` 是 human 的意思，把数字显示成 G、M 这种人能看懂的单位，不加就是一长串字节数。
- `df -h`：看磁盘每个分区用了多少、剩多少。重点看 Use% 那一列，超过 90% 就要处理了。
- `systemctl is-active nginx`：问系统「nginx 服务还活着吗」。活着回 `active`，死了回 `inactive`。`sshd` 是远程登录服务，它死了你就连不上机器了，所以也要查。

正常应该看到：敲完没任何报错，直接回到命令提示符。没消息就是好消息——Linux 里很多命令成功时什么都不说。

#### 第 2 步：给脚本加「能运行」的权限

这一步干什么：刚写的文件默认只是个文本，不能直接运行，要给它加执行权限。

```bash
chmod +x /root/patrol.sh
```

- `chmod`：修改文件权限的命令。
- `+x`：加上「可执行」权限（x = execute）。不加这步，下一步会报 `Permission denied`（没权限）。
- 正常看到：没报错。

#### 第 3 步：运行脚本

```bash
/root/patrol.sh
```

- 直接写文件的完整路径就能运行它（因为已经加了执行权限）。
- 正常看到：依次打印五段结果——时间、负载、内存、磁盘、两个服务的 `active`。

### 第二部分：Nginx 多站点

#### 第 4 步：建两个网站的目录和首页

**在哪台机器**：原机 .100。
这一步干什么：每个网站一个文件夹，里面放一个首页文件，内容写上站名，方便验证打开的是哪个站。

先建文件夹：

```bash
mkdir -p /data/www/site1
mkdir -p /data/www/site2
ls /data/www/
```

- `mkdir`：建文件夹（make directory）。
- `-p`：父目录不存在就一起建（/data/www 不存在时自动建），而且文件夹已存在也不报错。养成习惯加 `-p`。
- `ls /data/www/`：看这个目录里有什么，正常看到 site1、site2 两个文件夹。

再手动写 site1 的首页：

```bash
vim /data/www/site1/index.html
```

按 `i` 进入输入模式，敲一行 `site1 OK`，然后 `Esc`，输入 `:wq` 回车保存退出。`index.html` 是网站默认首页的文件名，浏览器打开网址时 Nginx 就找它。

同样写 site2 的首页：

```bash
vim /data/www/site2/index.html
```

按 `i`，敲一行 `site2 OK`，`Esc`，`:wq` 回车。

写完检查一下内容对不对：

```bash
cat /data/www/site1/index.html
cat /data/www/site2/index.html
```

- `cat 文件`：把文件内容打印到屏幕。正常分别看到 `site1 OK` 和 `site2 OK`。

#### 第 5 步：手动写 site1 的站点配置

**在哪台机器**：原机 .100。
这一步干什么：新建配置文件，告诉 Nginx「8081 端口来的访问，去 /data/www/site1 找网页，日志写到 site1 的日志文件」。

```bash
vim /etc/nginx/conf.d/site1.conf
```

按 `i` 进入输入模式，把下面内容逐行敲进去（注意每行结尾的分号）：

```nginx
server {
    listen 8081;
    server_name _;
    root /data/www/site1;
    index index.html;
    access_log /var/log/nginx/site1.access.log;
    error_log /var/log/nginx/site1.error.log;
}
```

敲完 `Esc`，输入 `:wq` 回车保存退出。

逐行解释：

- 配置文件放在 `/etc/nginx/conf.d/` 目录里，Nginx 启动时会自动加载这个目录下所有 `.conf` 文件。一个站点一个文件，以后改哪个站就改哪个文件，不会误伤别的站。
- `server { ... }`：一个 server 块就是一个站点。
- `listen 8081;`：监听 8081 端口。注意每行结尾的分号 `;` 不能漏，漏了 Nginx 会报错。
- `server_name _;`：域名。`_` 是占位符，意思是「不挑域名，什么域名来都接待」。我们用端口区分站点，所以这里随便写。
- `root /data/www/site1;`：网站文件放在这个文件夹。
- `index index.html;`：访问网址时默认打开 index.html。
- `access_log`：访问日志，谁在什么时间访问了什么，记在这个文件。
- `error_log`：错误日志，页面打不开时来这里看原因。
- 两个站点日志分开，是真实工作里的规范：site1 被攻击刷流量时，日志不会把 site2 的记录淹没，排查也快。

#### 第 6 步：手动写 site2 的站点配置

**在哪台机器**：原机 .100。打开新文件：

```bash
vim /etc/nginx/conf.d/site2.conf
```

按 `i`，敲下面内容（和 site1 结构一样，只改端口、目录、日志名），敲完 `Esc`，`:wq` 回车：

```nginx
server {
    listen 8082;
    server_name _;
    root /data/www/site2;
    index index.html;
    access_log /var/log/nginx/site2.access.log;
    error_log /var/log/nginx/site2.error.log;
}
```

小技巧：也可以复制 site1 的文件再改三处：`cp /etc/nginx/conf.d/site1.conf /etc/nginx/conf.d/site2.conf`，然后 `vim /etc/nginx/conf.d/site2.conf`，把 8081 改 8082、两个 site1 改 site2（日志名里的 site1 也要改），`Esc` 后 `:wq`。真实工作里复制改比手敲全篇更常见，但改完必须逐行检查有没有漏改。

#### 第 7 步：先检查配置，再启动 Nginx

这一步干什么：改完配置先让 Nginx 自己检查一遍有没有写错，确认没问题再重启生效。这是运维的铁律：**不检查就重启，配置写错会导致网站直接挂掉。**

```bash
nginx -t
systemctl enable nginx
systemctl restart nginx
```

- `nginx -t`：只检查配置文件对不对，不启动。`-t` 是 test。
- `systemctl enable nginx`：设置开机自启。服务器重启后 Nginx 自动起来，不用人工登录启动。
- `systemctl restart nginx`：重启服务，让新配置生效。
- 正常看到：`nginx -t` 输出两行，`syntax is ok`（语法没问题）和 `test is successful`（检查通过）。如果报错，它会告诉你哪个文件第几行有问题，改完再查。

## 怎么验证做成功了

1. **巡检脚本**：运行 `/root/patrol.sh`，能看到五段结果，最后两行是 `active`。
2. **站点一**：在你自己电脑的浏览器打开 http://192.168.9.100:8081/ ，页面显示 `site1 OK`。
3. **站点二**：浏览器打开 http://192.168.9.100:8082/ ，页面显示 `site2 OK`。
   - 注意端口前面是冒号 `:` 不是斜杠，写成 `192.168.9.100/8081` 是打不开的。
4. **不用浏览器也能验**，在虚拟机里敲：

```bash
curl http://127.0.0.1:8081/
curl http://127.0.0.1:8082/
```

- `curl`：在命令行里访问网址，把网页内容打印出来。
- `127.0.0.1`：代表本机自己。
- 正常看到：分别返回 `site1 OK` 和 `site2 OK`。

5. **日志分开**：访问过两个站点后，看日志文件生成了没有：

```bash
ls -lh /var/log/nginx/
```

- `ls -lh`：列出文件，`-l` 显示详情，`-h` 用人类单位显示大小。
- 正常看到：site1、site2 各自的 access.log 和 error.log 都在。

## 遇到的问题和怎么解决的

> 说明：这一篇是 2026-12-28 晚做的，当晚的终端截图没有保存下来（截图目录里只剩 12-29 的），所以这里用文字写清现象，注明截图缺失。下次实操记得留图。

### 问题 1：yum 装软件报 404 / 源失效

- 现象：`yum install` 时下载失败，报 404 或连接超时。（截图缺失）
- 原因：CentOS 7 已经停止维护，官方源很多下线了，默认源地址指向的服务器已经没了。
- 解决：换成国内镜像的归档源（清华 vault、华为云镜像等）。我们实操中多次靠换源绕过去。具体换源步骤是通用做法：把 `/etc/yum.repos.d/` 里的源文件备份后，换成镜像站的 CentOS 7 归档源，再 `yum clean all && yum makecache` 重建缓存。实在装不上的包（比如后面 FTP 那篇的 vsftpd），就从镜像站把 rpm 包下载下来手动 `rpm -ivh` 安装。

### 问题 2：脚本运行报 Permission denied

- 现象：敲 `/root/patrol.sh` 回 `Permission denied`。（截图缺失）
- 原因：文件没有执行权限，系统只把它当普通文本。
- 解决：`chmod +x /root/patrol.sh`，再运行。

### 问题 3：Nginx 启动失败，先看 nginx -t 说什么

- 现象：`systemctl restart nginx` 失败。（截图缺失）
- 原因：绝大多数是配置文件写错（漏分号、括号不配对），或者端口被别的程序占用。
- 解决：先 `nginx -t`，它会报出出错的文件和行号；怀疑端口被占就查：

```bash
ss -tlnp | grep 8081
```

- `ss -tlnp`：看本机所有正在监听的端口。`-t` TCP，`-l` 只看监听中的，`-n` 显示数字端口，`-p` 显示是哪个程序占的。
- `| grep 8081`：管道符 `|` 把前面命令的输出交给 `grep` 过滤，只留带 8081 的行。
- 如果 8081 已被别的程序占着，换一个没人用的端口，或者把占端口的程序停掉。

### 问题 4：浏览器打不开，但 curl 本机是好的

- 现象：虚拟机里 `curl 127.0.0.1:8081` 正常，自己电脑浏览器打开 192.168.9.100:8081 超时。（截图缺失）
- 原因：通常是防火墙拦了端口，或者网址写错（端口前写成斜杠）。
- 解决：先确认网址格式是 `http://192.168.9.100:8081/`；再查防火墙，练习环境可以放行端口（通用做法）：

```bash
firewall-cmd --add-port=8081/tcp --permanent
firewall-cmd --add-port=8082/tcp --permanent
firewall-cmd --reload
```

- `--permanent`：永久生效（不加的话重启就没了）；`--reload`：让刚加的规则立刻生效。

## 面试怎么讲

「我先写了个巡检脚本，把负载、内存、磁盘和关键服务状态一条命令查完。然后在一台 CentOS 7 上用 Nginx 跑了两个站点，用不同端口区分，配置文件一个站点一个文件放在 conf.d 里，访问日志和错误日志也分开。改配置前我都会先 nginx -t 检查再重启，避免配置写错把网站弄挂。最后用浏览器和 curl 分别验证两个站点返回各自的页面。」

## 附：脚本一键版（对照，手动做熟后再看）

手动版做的是同一件事，脚本版只是把写文件换成一条 cat 命令。理解了手动版，再看这个就懂了：

```bash
cat > /etc/nginx/conf.d/site1.conf <<'EOF'
server {
    listen 8081;
    server_name _;
    root /data/www/site1;
    index index.html;
    access_log /var/log/nginx/site1.access.log;
    error_log /var/log/nginx/site1.error.log;
}
EOF
```

`cat > 文件 <<'EOF' ... EOF` 的意思是：把两个 EOF 之间的内容写进文件。巡检脚本、site2 配置同理。

## 常用命令速查表

| 命令 | 干什么 |
|---|---|
| `/root/patrol.sh` | 一键巡检 |
| `chmod +x 文件` | 给文件加执行权限 |
| `uptime` | 看负载 |
| `free -h` | 看内存 |
| `df -h` | 看磁盘 |
| `systemctl is-active 服务名` | 查服务活没活 |
| `nginx -t` | 检查 Nginx 配置 |
| `systemctl restart nginx` | 重启 Nginx |
| `systemctl enable nginx` | Nginx 开机自启 |
| `curl http://127.0.0.1:8081/` | 命令行访问站点验证 |
| `ss -tlnp \| grep 端口` | 查端口被谁占 |
| `tail -f /var/log/nginx/site1.access.log` | 实时看站点访问日志 |

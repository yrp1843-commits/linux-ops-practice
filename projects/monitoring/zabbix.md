# 04 · Zabbix 三台监控与邮件报警

> 环境：CentOS 7.9 三台，原机 192.168.9.100 当监控中心，web01（.101）、web02（.102）是被监控的克隆机。FinalShell root 登录，浏览器操作网页。
> 这一篇做：装 Zabbix 监控三台机器，配 QQ 邮箱中文报警，亲手停掉一台的探头模拟故障，验证报警和恢复邮件。
> **操作方式说明**：本文按纯手动操作写——每步写清在哪台机器、用 vim 打开哪个文件、原来是什么改成什么、怎么保存退出，不用批量脚本代替。

## 这个技术是干什么的，为什么要用它

上一篇的巡检脚本是「人去查机器」。但机器一多，问题就来了：公司几十上百台服务器，难道每天挨个登录看？而且半夜三点机器挂了，巡检脚本不会自己打电话叫你起床。

**Zabbix** 就是解决这个的监控软件。打个比方，它像小区的监控室：每台服务器上装一个「探头」（叫 Agent），24 小时把 CPU、内存、磁盘、服务状态汇报给「监控中心」（叫 Server）；监控中心有个网页大屏，所有机器状态一目了然；哪台出问题，中心立刻按你设的规则发邮件报警。运维不用守着机器，机器自己会喊人。

为什么真实工作里必须有监控？因为故障发现得越早损失越小。磁盘快满了提前一周报警，你从容清理；等磁盘满了网站挂了再发现，就是事故。面试时「有没有做过监控报警」几乎是运维岗必问项，而我们这次是真做了一遍完整闭环：部署、加主机、配报警、模拟故障、收到邮件、恢复、收到恢复邮件。

几个词先混个脸熟，后面反复出现：

- **Server**：监控中心，收数据、判故障、发报警。
- **Agent**：装在被监控机器上的探头，负责采集和汇报。
- **模板（Template）**：一整套现成的监控项打包好的，比如「Template OS Linux」里有 CPU、内存、磁盘等几十项，套到主机上就全有了，不用一个个建。
- **监控项（Item）**：具体测什么，比如「CPU 使用率」。
- **触发器（Trigger）**：报警条件，比如「20 秒没数据就报警」。
- **报警媒介 / 动作（Action）**：出问题后通过什么方式通知谁，我们用邮件。

## 我们要做成什么样

```text
原机 192.168.9.100（监控中心）          web01 .101        web02 .102
┌──────────────────────────┐           ┌──────────┐      ┌──────────┐
│ Zabbix Server（收数据）   │ ←─汇报──  │ Agent探头 │      │ Agent探头 │
│ Zabbix Agent（监控自己）  │           └──────────┘      └──────────┘
│ Web前端 httpd:8080       │
│ MySQL（存监控数据）       │     故障时：Server → QQ邮箱SMTP → 你的邮箱收到中文报警
└──────────────────────────┘
网页地址：http://192.168.9.100:8080/zabbix（Admin / zabbix）
```

目标清单：

1. 网页能打开登录，三台主机都在监控列表里，状态图标变绿。
2. web02 有快速心跳监控，故障 20 秒左右就能触发。
3. 停掉 web02 的 Agent，能收到中文报警邮件；恢复后收到中文恢复邮件。

## 准备工作

1. 三台虚拟机都开机，FinalShell 三个标签分别连上 .100、.101、.102。
2. 原机 MySQL 在跑（上一篇的环境），记住 socket 在 /tmp/mysql.sock。
3. 一个 QQ 邮箱，并生成 **SMTP 授权码**：QQ 邮箱网页版 → 设置 → 账户 → 开启 SMTP 服务 → 生成授权码。**授权码不是 QQ 密码**，是专门给第三方软件发邮件用的，自己保管，不要发给任何人、不要写进文档。
4. 心理准备：这篇是四篇里最难的，难点不在 Zabbix 本身，而在 CentOS 7 源失效、PHP 版本太老这些环境问题。我们实操时就是一路绕过去的，下面把绕法写清。

## 一步步做

### 第一部分：原机装监控中心

#### 第 1 步：装 Server 和 Agent

**在哪台机器**：原机 .100 的 FinalShell 窗口。这一步干什么：原机既是监控中心（Server），也要监控自己，所以探头（Agent）一起装。

```bash
yum install -y zabbix-server-mysql zabbix-agent
```

- `zabbix-server-mysql`：Server 程序（名字带 mysql 表示它用 MySQL 存数据）。
- `zabbix-agent`：探头。
- 源失效时先换清华 vault 等归档源再装（和前面几篇同一个坑）。
- 正常看到：安装完成不报错。

#### 第 2 步：给 Zabbix 建数据库并导入表

这一步干什么：监控数据（每台机器每分钟的 CPU、内存……）要存进 MySQL。先建一个专用库、专用账号，再把 Zabbix 官方的表结构导进去。

```bash
mysql -uroot -S /tmp/mysql.sock -e "CREATE DATABASE zabbix CHARACTER SET utf8mb4;"
mysql -uroot -S /tmp/mysql.sock -e "CREATE USER 'zabbix'@'localhost' IDENTIFIED BY '<your-password>';"
mysql -uroot -S /tmp/mysql.sock -e "GRANT ALL ON zabbix.* TO 'zabbix'@'localhost';"
zcat /usr/share/doc/zabbix-server-mysql*/create.sql.gz | mysql -uzabbix -p -S /tmp/mysql.sock zabbix
```

逐行解释：

- 前三行就是上一篇学的建库、建账号、授权，只不过这次用 `-e` 一行一句直接执行，不用进 mysql 交互界面。`CHARACTER SET utf8mb4` 是指定字符集，保证中文主机名、报警内容不乱码。
- 第四行是导入表结构：
  - `create.sql.gz` 是 Zabbix 安装包自带的建表文件（压缩包），路径在 /usr/share/doc/ 下面，版本号目录名不确定所以用 `*` 通配。
  - `zcat`：把压缩包内容直接打印出来（不用先解压）。
  - `|` 管道：把打印出来的建表 SQL 交给后面的 mysql 执行。
  - `mysql -uzabbix -p -S /tmp/mysql.sock zabbix`：用刚建的 zabbix 账号登录，操作 zabbix 库。`-p` 会提示输密码。
- 正常看到：导入过程没报错。验证一下表建好了：

```bash
mysql -uzabbix -p -S /tmp/mysql.sock -e "USE zabbix; SHOW TABLES;"
```

能列出一大堆表名，就是成功。

#### 第 3 步：告诉 Server 数据库在哪

这一步干什么：Server 启动时要连数据库，得把库名、账号、密码写进它的配置文件。

**在哪台机器**：原机 .100。先备份再打开配置文件：

```bash
cp /etc/zabbix/zabbix_server.conf /etc/zabbix/zabbix_server.conf.bak
vim /etc/zabbix/zabbix_server.conf
```

打开后逐项找、逐项改（在 vim 里按 `Esc` 后输入 `/DBName` 回车可以跳到那一行，`n` 跳下一处；改的时候按 `i` 进入输入模式）：

- `DBHost=`：原来可能是被注释的 `# DBHost=localhost`，去掉行首的 `#`，确认是 `DBHost=localhost`。
- `DBName=`：原来是 `DBName=zabbix`，不用改，确认即可。
- `DBUser=`：原来是 `DBUser=zabbix`，不用改，确认即可。
- `DBPassword=`：原来是被注释的 `# DBPassword=`，去掉 `#`，在等号后面填第 2 步设的练习密码，改成 `DBPassword=<your-password>`。
- `DBSocket=`：原来是被注释的 `# DBSocket=/tmp/mysql.sock`，去掉 `#`，确认是 `DBSocket=/tmp/mysql.sock`。如果原来写的是别的路径，改成这个。

全部改完按 `Esc`，输入 `:wq` 回车保存退出。再核对一遍：

```bash
grep -E '^DB' /etc/zabbix/zabbix_server.conf
```

- `grep -E '^DB'`：只显示以 DB 开头的行（`^` 表示行首），带 # 的注释行不会显示。正常看到上面五行，值都正确。

最终这几行应该是：

```ini
DBHost=localhost
DBName=zabbix
DBUser=zabbix
DBPassword=<your-password>
DBSocket=/tmp/mysql.sock
```

- **大坑：DBSocket 必须写 /tmp/mysql.sock。** 我们的 MySQL socket 在这里，不写或写错，Server 连不上库、直接起不来，报错还不容易看懂。
- vi 操作：按 i 编辑，改完 Esc，`:wq` 保存退出。嫌 vi 难用也可以用 FinalShell 的文件编辑功能改。

#### 第 4 步：装网页前端（PHP 7.2 + httpd 8080）

这一步干什么：Zabbix 的网页是用 PHP 写的，需要 PHP 7.2 和一个网页服务器（httpd）。**这是全篇环境最难的一步**：CentOS 7 自带的 PHP 版本太老跑不了 Zabbix 5.0 的前端，我们实操时 PHP 7.2 是从清华 vault 的 SCL 源装的（SCL 是「软件集」，能在老系统上装新版本软件，和系统自带版本共存），前端文件是手动部署到 httpd 目录的。

```bash
yum install -y httpd
cp -r /usr/share/zabbix /var/www/html/
```

- `yum install -y httpd`：装 Apache 网页服务器。
- PHP 7.2 从清华 vault SCL 源安装（rh-php72 系列包），这一步的源配置是通用做法：把 SCL 源指向清华 vault 归档地址后 yum 安装。源失效时所有包都得这么绕，这也是 CentOS 7 练手的真实日常。
- `cp -r /usr/share/zabbix /var/www/html/`：把 Zabbix 前端文件拷到 httpd 的网站根目录。`cp -r` 是复制整个文件夹。拷完后网页路径就是 /zabbix。

再手动把 httpd 端口改成 8080（原机 .100）：

```bash
cp /etc/httpd/conf/httpd.conf /etc/httpd/conf/httpd.conf.bak
vim /etc/httpd/conf/httpd.conf
```

打开后按 `Esc`，输入 `/Listen` 回车跳到监听行。原来是 `Listen 80`，按 `i` 进入输入模式，把 `80` 改成 `8080`，改成 `Listen 8080`。然后 `Esc`，输入 `:wq` 回车保存退出。检查：`grep '^Listen' /etc/httpd/conf/httpd.conf` 应显示 `Listen 8080`。

为什么改？80 端口要留给 Nginx（上一篇的站点和后面的负载均衡都用），httpd 避开它。

#### 第 5 步：启动全部服务

```bash
systemctl enable httpd zabbix-server zabbix-agent php-fpm
systemctl restart httpd zabbix-server zabbix-agent php-fpm
```

- 四个服务：httpd（网页）、zabbix-server（监控中心）、zabbix-agent（原机自己的探头）、php-fpm（PHP 运行器，网页靠它执行 PHP 代码）。
- 一条 systemctl 命令后面跟多个服务名，就是批量操作。
- 正常看到：没报错。浏览器打开 http://192.168.9.100:8080/zabbix 能看到登录页，账号 Admin、密码 zabbix（Zabbix 默认练习口令，真实环境必须改）能登录进去。

### 第二部分：克隆机处理（web01、web02 都要做）

#### 第 6 步：停掉克隆机自带的中心服务

**在哪台机器**：web01、web02 各做一遍（一台做完切另一台窗口重复）。

这一步干什么：web01、web02 是原机克隆出来的，身上也带着 Zabbix Server、httpd、php-fpm。它们是被监控的，不需要当中心，留着白占资源还可能冲突。全部停掉并禁止开机自启，只留 Agent。

在 web01、web02 上分别敲：

```bash
systemctl stop zabbix-server httpd php-fpm
systemctl disable zabbix-server httpd php-fpm
```

- `stop` 是现在停，`disable` 是以后开机也不启动。两个都要做，只 stop 不 disable，重启后它们又回来了。
- 正常看到：没报错（服务本来没起会有提示，不影响）。

#### 第 7 步：探头指向监控中心

这一步干什么：告诉 web01、web02 的探头「数据汇报给 .100」。

**在哪台机器**：web01 和 web02 各做一遍（先在 web01 的 FinalShell 窗口做完，再切到 web02 窗口做同样的事，只是 Hostname 不同）。先备份再打开：

```bash
cp /etc/zabbix/zabbix_agentd.conf /etc/zabbix/zabbix_agentd.conf.bak
vim /etc/zabbix/zabbix_agentd.conf
```

打开后逐项找、逐项改（`Esc` 后输入 `/Server=` 回车跳转，`i` 进入输入模式修改）：

- `Server=`：原来是 `Server=127.0.0.1`，改成 `Server=192.168.9.100`。
- `ServerActive=`：原来是 `ServerActive=127.0.0.1`，改成 `ServerActive=192.168.9.100`。
- `Hostname=`：原来是 `Hostname=Zabbix server`，改成 `Hostname=web01`（在 web02 上改成 `Hostname=web02`）。

全部改完 `Esc`，输入 `:wq` 回车保存退出。再核对：

```bash
grep -E '^Server=|^ServerActive=|^Hostname=' /etc/zabbix/zabbix_agentd.conf
```

正常看到三行，值和下面一致：

```ini
Server=192.168.9.100
ServerActive=192.168.9.100
Hostname=web01
```

- `Server`：允许哪个中心来向探头要数据（被动模式）。
- `ServerActive`：探头主动向哪个中心汇报（主动模式）。两个都写 .100。
- `Hostname`：这台机器在监控系统里的名字。web01 写 web01，web02 写 web02。**必须和下一步在网页里建的主机名一字不差**，对不上数据进不来，这是新手最常见的坑。
- 原机自己的 Agent 同理：Server 写 127.0.0.1 或 .100，Hostname 写原机主机名。

改完重启探头：

```bash
systemctl enable zabbix-agent
systemctl restart zabbix-agent
```

### 第三部分：在网页里把三台加进监控

这步全在浏览器点。打开 http://192.168.9.100:8080/zabbix 登录（Admin / zabbix）。

1. 左侧菜单「配置 → 主机 → 创建主机」。
2. 主机名称填 `web01`（和 Agent 里 Hostname 一致），群组选 `Linux servers`。
3. 接口那里添加 Agent 接口：IP 填 192.168.9.101，端口 10050（Agent 的默认端口，不用改）。
4. 切到「模板」页签，关联 `Template OS Linux` 模板。模板就是几十个现成监控项的打包，套上就有 CPU、内存、磁盘、网络等全套监控。
5. 保存。web02 同样加一遍（名称 web02，IP .102），原机也加进去。
6. 去「监测 → 主机」列表看：三台的可用性 ZBX 图标变绿，就是数据通了。刚加完要等一两分钟，图标灰着先别慌。

### 第四部分：快速心跳（让报警来得快）

这一步干什么：模板里的监控项采集间隔比较长（几分钟一次），机器挂了要等好几分钟才报警。我们给 web02 加一个 10 秒采一次的「心跳」，20 秒没数据就判定故障，报警快得多。真实工作里关键服务都会做这种快速探测。

在网页里：web02 主机 → 监控项 → 创建监控项：

- 名称：快速心跳
- 键值：`agent.hostname`（探头汇报自己的主机名，活着才有数据）
- 更新间隔：`10s`

再建触发器（web02 主机 → 触发器 → 创建触发器）：表达式用 `nodata` 函数，意思是「快速心跳这个监控项 20 秒没有新数据就触发」，严重性选「警告」或「严重」。

正常看到：监控项的最新数据里，每 10 秒多一条主机名记录。

### 第五部分：QQ 邮箱邮件报警

这一步干什么：出问题时，Zabbix 通过 QQ 邮箱的 SMTP 服务把报警邮件发到你邮箱。**SMTP 授权码自己在 QQ 邮箱设置里生成、自己填写，不要发给任何人。**

在网页里依次配：

1. 「管理 → 报警媒介类型 → Email」：SMTP 服务器填 `smtp.qq.com`，端口 `465`，勾选 SSL，用户名填你的 QQ 邮箱，密码填 **SMTP 授权码**（不是 QQ 密码，填错发不出去）。
2. 「管理 → 用户 → Admin → 报警媒介」：添加 Email，收件人填你的邮箱，状态启用。
3. 「配置 → 动作 → 创建动作」：条件选触发器严重性达到警告以上，操作选「发送消息」给 Admin，媒介选 Email。恢复操作也要配，这样故障恢复时也会发邮件。
4. 报警和恢复的消息模板改成中文，写清主机名、问题名称、发生时间。英文模板你看不懂，半夜收到也白搭——我们实操时第一封报警就是英文的，确认能收到后立刻改成了中文。

正常看到：配置保存不报错。真正的成功看下一步实测。媒介类型页面一般有「测试」按钮，可以先发一封测试邮件验证授权码对不对（通用做法）。

### 第六部分：模拟故障，验证报警闭环

这一步是整篇的高光：亲手制造一次故障，看报警和恢复邮件是不是真到邮箱。面试讲这段最有说服力。

1. 在 web02 的 FinalShell 窗口停掉探头（模拟机器故障）：

```bash
systemctl stop zabbix-agent
```

2. 看网页「监测 → 主机」：web02 变红，「监测 → 问题」里出现快速心跳触发的问题。
3. 等邮件：我们实测约 3 分钟内收到报警邮件（第一封是英文模板，改中文后是中文的）。
4. 在 web02 窗口恢复探头：

```bash
systemctl start zabbix-agent
```

5. 再等邮件：收到中文恢复邮件，网页上的问题自动消失。

报警收到 + 恢复收到 + 问题自动消失，这叫**报警闭环**。只配不测的报警，关键时刻多半是哑的。

## 怎么验证做成功了

1. 浏览器打开 http://192.168.9.100:8080/zabbix ，Admin / zabbix 能登录。看登录页和左侧菜单是否完整显示。
2. 「监测 → 主机」里三台主机 ZBX 图标全绿。点进 web01 能看到 CPU、内存等最新数据在更新。
3. 停 web02 的 Agent：网页变红 + 邮箱收到中文报警邮件（看邮件标题里的主机名和问题）。
4. 恢复 web02 的 Agent：收到中文恢复邮件，网页问题消失。
5. 命令行辅助验证（在原机）：

```bash
systemctl is-active zabbix-server httpd php-fpm zabbix-agent
ss -tlnp | grep -E '8080|10051|10050'
```

- 第一行四个服务都回 `active`。
- 第二行看端口：8080 是网页，10051 是 Server 收数据的端口，10050 是 Agent 端口。`-E '8080|10051|10050'` 表示匹配任意一个。

## 遇到的问题和怎么解决的

> 说明：这一篇是 2026-12-28 晚做的，当晚终端截图没有保存（截图目录只剩 12-29 的），以下用文字写清现象，注明截图缺失。报警邮件的截图当时用户发过，但不在截图目录里，同样注明缺失。

### 问题 1：CentOS 7 源失效 + PHP 版本太老（环境难点）

- 现象：yum 装包 404；系统自带 PHP 版本太老，Zabbix 前端打不开或报 PHP 错误。（截图缺失）
- 原因：CentOS 7 已停止维护，官方源下线；自带 PHP 是老版本，Zabbix 5.0 前端要求 PHP 7.2 以上。
- 解决：换清华 vault 归档源；PHP 7.2 从清华 vault 的 SCL 源装（rh-php72 系列），和系统 PHP 共存；前端文件手动拷到 /var/www/html/，httpd 改 8080 端口。教训：在老系统上部署，先确认源和运行时版本，这是最耗时间的部分。

### 问题 2：Zabbix Server 起不来（连不上数据库）

- 现象：`systemctl restart zabbix-server` 失败或起来又退出。（截图缺失）
- 原因：最常见是数据库连接信息不对，尤其是 DBSocket 没写 /tmp/mysql.sock，或者 DBPassword 写错。
- 解决：先看日志定位，不要瞎猜：

```bash
tail -50 /var/log/zabbix/zabbix_server.log
```

- `tail -50`：看日志文件最后 50 行，错误原因一般在最后。
- 对照检查 /etc/zabbix/zabbix_server.conf 里 DBName、DBUser、DBPassword、DBSocket 四项，改完重启。

### 问题 3：主机加了，ZBX 图标一直灰/红，没数据

- 现象：网页里主机建好了，但可用性图标不变绿，最新数据是空的。（通用坑）
- 原因：三查——①Agent 没起；②Agent 配置里 Server 没写 .100；③Agent 的 Hostname 和网页主机名对不上（一字不差，包括大小写）。
- 解决：

```bash
systemctl status zabbix-agent
grep -E 'Server=|Hostname=' /etc/zabbix/zabbix_agentd.conf
```

- 第一行看探头活没活；第二行把配置里的 Server 和 Hostname 拎出来核对。`grep -E 'Server=|Hostname='` 是只显示含这两项的行。
- 再 ping 一下 .100 网络通不通，防火墙有没有拦 10050 端口。

### 问题 4：克隆机资源占用高 / 服务冲突

- 现象：web01、web02 上也有 zabbix-server、httpd 在跑，占内存。（截图缺失）
- 原因：克隆机是原机整盘复制的，服务全带过来了。
- 解决：第 6 步停掉并 disable 这三个服务，只留 Agent。记住克隆机的通用原则：**克隆完先清理不该有的服务和身份**（后面 MySQL 主从那篇克隆机 UUID 相同也是同一类问题）。

### 问题 5：报警邮件收不到

- 现象：网页问题出现了，邮箱没动静。（通用坑）
- 原因：多半是授权码填错（用了 QQ 密码而不是 SMTP 授权码）、端口 465 和 SSL 没配对、动作没配或条件没匹配上。
- 解决：先看「报表 → 动作日志」，那里记录每次发送成功还是失败、失败原因。媒介类型里点「测试」单独验证发信通道；通道通了再查动作配置。分段排查，别一起乱改。

### 问题 6：报警太慢，故障几分钟才知道

- 现象：停了 Agent，好几分钟后才报警。（截图缺失）
- 原因：模板默认监控项采集间隔长，触发器要等数据超时。
- 解决：第四部分的快速心跳——10 秒采集 agent.hostname，nodata 20 秒触发。我们实测报警在约 3 分钟内到达邮箱（邮件发送本身也有延迟）。

### 问题 7：报警邮件是英文的，看不懂

- 现象：第一封报警邮件全英文。（截图缺失，用户当时截图确认收到）
- 原因：Zabbix 默认模板是英文。
- 解决：把动作的报警和恢复消息模板改成中文，写清主机、问题、时间。改完后恢复邮件就是中文的，用户确认收到。工具配好只是第一步，**报警内容要让值班的人一眼看懂**。

## 面试怎么讲

「我用 Zabbix 5.0 监控了三台 CentOS 7：原机部署 Server、前端和 MySQL 存数据，克隆机只跑 Agent，克隆带过来的 Server 和 httpd 我停掉并禁用了。主机套了 Linux 模板，另外给 web02 加了 10 秒采集的心跳监控项、20 秒无数据触发，报警走 QQ 邮箱 SMTP，模板改成了中文。最后停掉 web02 的 Agent 模拟故障，报警邮件和恢复邮件都收到了，闭环验证过。部署时 CentOS 7 源失效、PHP 版本不够，是换清华归档源和 SCL 的 PHP 7.2 绕过去的。」

## 常用命令速查表

| 命令 | 干什么 |
|---|---|
| `systemctl restart zabbix-server zabbix-agent httpd php-fpm` | 重启监控中心全套 |
| `systemctl stop zabbix-server httpd php-fpm`（克隆机） | 停克隆机多余服务 |
| `systemctl disable zabbix-server httpd php-fpm`（克隆机） | 禁止开机自启 |
| `tail -50 /var/log/zabbix/zabbix_server.log` | 看 Server 日志排障 |
| `grep -E 'Server=\|Hostname=' /etc/zabbix/zabbix_agentd.conf` | 核对探头配置 |
| `systemctl status zabbix-agent` | 看探头状态 |
| `ss -tlnp \| grep -E '8080\|10051\|10050'` | 查网页/Server/Agent 端口 |
| `mysql -uzabbix -p -S /tmp/mysql.sock -e "USE zabbix; SHOW TABLES;"` | 验证 Zabbix 库 |
| 网页 http://192.168.9.100:8080/zabbix | 监控大屏（Admin / zabbix） |

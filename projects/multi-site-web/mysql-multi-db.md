# 02 · MySQL 多库多账号与备份

> 环境：CentOS 7.9 原机 192.168.9.100，MySQL 5.7.37 已装好在跑，root 无密码，FinalShell root 登录。
> 这一篇做：给两个网站各建一个数据库、各建一个账号，互相看不见对方的库，再把库备份成文件。
> **操作方式说明**：本文按纯手动操作写，全部在原机 .100 上手动敲 SQL，不用脚本批量代替。

## 这个技术是干什么的，为什么要用它

网站的数据（用户、订单、文章）都存在**数据库**里，MySQL 是最常用的数据库软件。上一篇我们在一台机器上跑了两个网站，这一篇给它们各配一个数据库。

为什么不能两个网站共用一个数据库账号？打个比方：两个租户合租一套房，如果共用一把大门钥匙，甲租户能进乙租户的房间。网站也一样——site1 的程序如果被黑客攻破，黑客拿到的数据库账号如果权限太大，就能把 site2 的数据也偷走甚至删掉。所以规范做法是**最小权限**：每个网站一个独立账号，这个账号只能操作自己的库，别人的库连看都看不见。损失被锁在一个站里。

**备份**同样是保命的：误删、硬盘坏、被勒索病毒加密，任何一种都能让数据全没。有备份文件，十几分钟就能恢复；没备份，哭都没用。运维有一句行话：没有备份的操作都是耍流氓。`mysqldump` 就是 MySQL 自带的备份工具，把整个库导出成一个 .sql 文本文件。

## 我们要做成什么样

```text
MySQL（192.168.9.100，端口 3306）
 ├─ site1db 库  ←  只有 site1_user 能操作
 └─ site2db 库  ←  只有 site2_user 能操作

site1_user 碰 site2db → 被拒绝（ERROR 1044）← 这是成功标志
备份文件：/root/backup/site1db.sql、/root/backup/site2db.sql
```

目标清单：

1. 两个库、两个账号建好，各自只能用自己的库。
2. 故意用 site1 的账号去碰 site2 的库，被系统拒绝。
3. 两个库都备份成 .sql 文件放在 /root/backup/。

## 准备工作

1. FinalShell 连上 192.168.9.100，root 登录。
2. 确认 MySQL 在跑：

```bash
ss -tlnp | grep 3306
```

- 3306 是 MySQL 的默认端口。正常看到一行 LISTEN，说明 MySQL 在监听。
3. **记住一个大坑**：我们这台机器的 MySQL，socket 文件在 `/tmp/mysql.sock`（socket 是本机程序和 MySQL 通信的一个特殊文件）。登录和备份时都要加 `-S /tmp/mysql.sock` 指定它，忘了就连不上。这是我们实操时真实踩到的，原因见最后。

## 一步步做

### 第 1 步：用 root 登录 MySQL

**在哪台机器**：原机 .100 的 FinalShell 窗口。
这一步干什么：root 是 MySQL 的最高管理员，建库建账号要用它。

```bash
mysql -uroot -S /tmp/mysql.sock
```

- `mysql`：MySQL 的命令行客户端。
- `-uroot`：用 root 用户登录（u = user，后面紧跟用户名）。
- `-S /tmp/mysql.sock`：指定 socket 文件位置（S 大写）。不写的话它去默认位置找，找不到就报错。
- 正常看到：出现 `mysql>` 提示符，说明进去了。退出输 `exit` 回车。

### 第 2 步：建两个数据库

这一步干什么：在 MySQL 里建两个独立的「数据仓库」，一个站一个。以下命令都在 `mysql>` 提示符里敲，每行以分号 `;` 结尾。

```sql
CREATE DATABASE site1db;
CREATE DATABASE site2db;
```

- `CREATE DATABASE 库名;`：建库。SQL 语句习惯大写，但小写也能执行。
- 正常看到：每行回 `Query OK, 1 row affected`。

### 第 3 步：建两个账号

```sql
CREATE USER 'site1_user'@'localhost' IDENTIFIED BY '<your-password>';
CREATE USER 'site2_user'@'localhost' IDENTIFIED BY '<your-password>';
```

- `CREATE USER '账号'@'来源' IDENTIFIED BY '<your-password>';`：建账号并设密码。把「练习密码」换成你自己定的练习密码（不要用真实重要密码）。
- `'localhost'` 的意思是：这个账号只能从本机登录。网站程序和数据库在同一台机器上，这样最安全。真实项目里数据库在另一台机器时，这里会写网站服务器的 IP，绝不写 `%`（任意来源）图省事。
- 正常看到：`Query OK`。

### 第 4 步：只给每个账号自己库的权限

这一步是整篇的核心：授权范围精确到「自己的库」，不多给一分。

```sql
GRANT ALL PRIVILEGES ON site1db.* TO 'site1_user'@'localhost';
GRANT ALL PRIVILEGES ON site2db.* TO 'site2_user'@'localhost';
FLUSH PRIVILEGES;
```

- `GRANT ALL PRIVILEGES ON 库名.* TO '账号'@'来源';`：把这个库的全部操作权限（增删改查、建表删表）给这个账号。
- `site1db.*` 里的 `*` 表示「这个库里的所有表」。
- 注意授权对象是 `site1db.*` 而不是 `*.*`：后者是所有库，那就没有隔离了，千万别写错。
- `FLUSH PRIVILEGES;`：刷新权限，让刚改的授权立刻生效。
- 正常看到：每行 `Query OK`。然后输 `exit` 退出 MySQL。

### 第 5 步：验证隔离——故意越界

**在哪台机器**：原机 .100（先在 mysql> 里输 `exit` 回车退回 Linux 命令行）。
这一步干什么：光建好不算数，要亲手验证 site1 的账号真的碰不了 site2 的库。回到 Linux 命令行敲：

```bash
mysql -usite1_user -p -S /tmp/mysql.sock -e "USE site2db;"
```

- `-usite1_user`：用 site1 的账号登录。
- `-p`：提示输入密码（回车后输第 3 步设的密码，输的时候屏幕不显示字符，这是正常的）。
- `-e "SQL语句"`：登录后直接执行这句 SQL 就退出，不用进交互界面。`USE site2db;` 是「切换到 site2db 库」。
- **正常看到：报错 `ERROR 1044 (42000): Access denied for user 'site1_user'@'localhost' to database 'site2db'`。**
- **记住：这个报错是好事！** 它证明最小权限生效了，site1 的账号被挡在 site2 的库门外。

### 第 6 步：验证自己的库能正常用

```bash
mysql -usite1_user -p -S /tmp/mysql.sock -e "USE site1db; SHOW TABLES;"
```

- `SHOW TABLES;`：列出当前库里的表。
- 正常看到：不报错。库是刚建的、里面还没有表，所以结果是空的（`Empty set`），这正常。能进去、不报错，就说明自己的库权限没问题。

### 第 7 步：备份两个库

**在哪台机器**：原机 .100 的 Linux 命令行（不是 mysql> 里面）。
这一步干什么：把库导出成 .sql 文件存好，以后出事能恢复。

```bash
mkdir -p /root/backup
mysqldump -uroot -S /tmp/mysql.sock site1db > /root/backup/site1db.sql
mysqldump -uroot -S /tmp/mysql.sock site2db > /root/backup/site2db.sql
ls -lh /root/backup/
```

- `mkdir -p /root/backup`：建备份目录。
- `mysqldump`：MySQL 备份工具。它把库的结构和数据翻译成一堆 SQL 语句打印出来。
- `-uroot -S /tmp/mysql.sock`：和登录时一样，指定用户和 socket。
- `site1db`：要备份的库名。
- `> /root/backup/site1db.sql`：把打印出来的内容重定向写进这个文件。没有这句，备份内容会哗哗打印在屏幕上，存不下来。
- `ls -lh`：确认文件生成了、大小不为 0。
- 正常看到：/root/backup/ 里有两个 .sql 文件。

恢复的方法（通用做法，先知道有这回事）：

```bash
mysql -uroot -S /tmp/mysql.sock site1db < /root/backup/site1db.sql
```

- `<` 是把文件内容喂给 mysql 执行，相当于把备份时的 SQL 重新跑一遍，库就回来了。

## 怎么验证做成功了

1. site1_user 碰 site2db → 报 `ERROR 1044`（被拒绝）。
2. site1_user 用 site1db → 不报错。
3. `ls -lh /root/backup/` 能看到 site1db.sql、site2db.sql 两个文件，大小不为 0。
4. 想再确认账号和授权，可以 root 登录后查（通用做法）：

```sql
SHOW DATABASES;
SELECT user, host FROM mysql.user;
SHOW GRANTS FOR 'site1_user'@'localhost';
```

- `SHOW DATABASES;` 列所有库，应该能看到 site1db、site2db。
- `SHOW GRANTS FOR ...` 看某个账号到底有哪些权限，确认只有自己库的那一条。

## 遇到的问题和怎么解决的

> 说明：这一篇是 2026-12-28 晚做的，当晚终端截图没有保存（截图目录只剩 12-29 的），以下用文字写清现象，注明截图缺失。

### 问题 1：登录报 Can't connect to local MySQL server through socket

- 现象：敲 `mysql -uroot` 直接报错，连不上。（截图缺失）
- 原因：我们的 MySQL 不是 yum 标准安装的，socket 文件不在默认位置，而是在 `/tmp/mysql.sock`。客户端去默认位置找，找不到。
- 解决：所有 mysql、mysqldump 命令都加 `-S /tmp/mysql.sock`。查 socket 在哪的通用方法：

```bash
find / -name "mysql.sock" 2>/dev/null
```

- `find / -name "mysql.sock"`：从根目录开始找名字叫 mysql.sock 的文件。`2>/dev/null` 是把「没权限」之类的报错扔掉，只看结果。

### 问题 2：跨库访问报 ERROR 1044，以为配错了

- 现象：site1_user 访问 site2db 报 1044。（截图缺失）
- 原因：这不是故障，是最小权限在起作用——我们本来就不许它碰。
- 判断标准：如果连**自己的**库都进不去，那才是配错了（查授权语句库名有没有写错、FLUSH 没有）。碰别人的库被拒，是预期结果，验证时要主动制造这个报错来证明隔离生效。

### 问题 3：备份文件是空的（0 字节）

- 现象：`ls -lh` 看到 .sql 文件大小为 0。（通用坑，实操时靠 ls 检查避免）
- 原因：mysqldump 执行失败了（比如忘了 -S、密码错），但 `>` 照样建了一个空文件，错误信息一闪而过没注意。
- 解决：备份完立刻 `ls -lh` 看大小，再 `head /root/backup/site1db.sql` 看文件开头有没有内容。备份不验证等于没备份。

### 问题 4：密码输对了还登不上（Access denied for user）

- 现象：报 `ERROR 1045: Access denied`。（通用坑）
- 原因：常见三种：密码记错；账号的来源写的是 localhost 却从别的机器连；建账号时密码里有特殊字符没处理好。
- 解决：先用 root 登录，`SELECT user, host FROM mysql.user;` 确认账号和来源；密码忘了就重设（通用做法）：

```sql
ALTER USER 'site1_user'@'localhost' IDENTIFIED BY '<your-password>';
FLUSH PRIVILEGES;
```

## 面试怎么讲

「两个站点我各建了一个库和一个账号，授权只给到自己库的全部权限，不给跨库权限。验证的时候我故意用 site1 的账号去访问 site2 的库，报 1044 被拒绝，证明隔离生效；访问自己的库是正常的。另外用 mysqldump 把两个库都备份成了 SQL 文件。还有个细节，我们那台 MySQL 的 socket 在 /tmp 下，登录和备份都要用 -S 指定路径，这个坑我踩过。」

## 常用命令速查表

| 命令 | 干什么 |
|---|---|
| `mysql -uroot -S /tmp/mysql.sock` | root 登录 MySQL |
| `CREATE DATABASE 库名;` | 建库 |
| `CREATE USER '账号'@'localhost' IDENTIFIED BY '<your-password>';` | 建账号 |
| `GRANT ALL PRIVILEGES ON 库名.* TO '账号'@'localhost';` | 只授权自己的库 |
| `FLUSH PRIVILEGES;` | 刷新权限 |
| `mysql -u账号 -p -S /tmp/mysql.sock -e "USE 库名;"` | 验证账号能不能进某个库 |
| `mysqldump -uroot -S /tmp/mysql.sock 库名 > 备份.sql` | 备份库 |
| `mysql -uroot -S /tmp/mysql.sock 库名 < 备份.sql` | 恢复库 |
| `SHOW DATABASES;` | 列所有库 |
| `SHOW GRANTS FOR '账号'@'localhost';` | 查账号权限 |
| `ss -tlnp \| grep 3306` | 确认 MySQL 在监听 |

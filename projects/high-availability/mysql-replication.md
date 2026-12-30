# 08 · MySQL 主从复制

## 这个技术是干什么的，为什么要用它

把数据库想成一本账本。主从复制就是：**主库是正本账本，从库是抄写员手里的副本**。有人在正本上写一笔，抄写员立刻在副本上抄一笔，副本永远和正本一样。

为什么要抄副本？三个原因：

1. **防丢数据**：正本所在机器硬盘坏了，副本还在，数据不丢。
2. **分担读压力**：写数据只能去主库，但查数据可以去从库。网站查的人多、写的人少，把查询分给从库，主库就轻松了，这叫读写分离。
3. **故障切换的基础**：主库挂了，从库有完整数据，才能顶上去当新主库（下一篇 MHA 就是干这个的）。

我们这次做的是**一主两从**：.100 是主库，.101、.102 是从库。用的是 GTID 模式，你可以理解成每笔账都有一个全球唯一的编号，抄写员按编号抄，不会漏也不会重。

## 我们要做成什么样

```
            写入
              ↓
      ┌──────────────┐
      │  .100 主库    │  ← 只有它能写
      └──────┬───────┘
        自动同步│自动同步
        ┌────┴────┐
        ↓         ↓
   .101 从库   .102 从库   ← 只能读，数据和主库一样
```

做完后在主库建表插数据，两台从库立刻能查到同一行。

## 准备工作

- 三台机器都开机，FinalShell 里已经连上三台，顶部有三个标签页，分别对应 192.168.9.100、192.168.9.101、192.168.9.102。
- 三台机器 MySQL 都已装好并能启动（5.7.37，`service mysql start`）。
- 三台机器网络互通，能互相 ping 通。
- 知道 MySQL 的 socket 位置：`/tmp/mysql.sock`。连 MySQL 时要带 `-S /tmp/mysql.sock`，不带会连不上。

连 MySQL 的完整命令长这样，后面经常用（在 shell 里敲，不是进 MySQL 后敲）：

```bash
/usr/local/mysql/bin/mysql -S /tmp/mysql.sock -uroot
```

拆开看：`mysql` 是客户端程序；`-S /tmp/mysql.sock` 指定 socket 文件（相当于告诉它数据库的门在哪）；`-uroot` 是用 root 用户登录。root 没设密码，所以不用 `-p`。敲完回车，提示符变成 `mysql>`，说明已经进到 MySQL 里面了，这时敲的是 SQL；想退出来敲 `exit;` 回车，提示符变回 `[root@...]#`。

## 手动操作约定

这篇假设你自己坐在电脑前，一台一台手动做，不靠批量工具一键下发。先说清几条约定，后面每一步都按这个来：

1. **切换机器 = 点 FinalShell 顶部标签**。文中说「切到 .101」，就是点顶部写着 192.168.9.101 的那个标签（如果你的标签是主机名，就点对应那台的标签）。点完先别急着敲命令，先确认自己在哪台：敲 `hostname -I` 回车，看输出的 IP 是不是你要操作的那台。对不上就别敲，先切对标签。
2. **一台做完、验证完，再做下一台**。不要三台同时敲，也不要开 FinalShell 的同步输入/广播功能——三台要写的内容有不一样的地方（比如 server-id），广播会写错。
3. **改文件都用 vim 手动改**。vim 新手操作就记这几下：
   - `vim /etc/my.cnf` 回车，打开文件。刚打开是「普通模式」，这时敲键盘字母不是打字，是发命令。
   - 按 `Shift+G`：跳到文件最后一行。
   - 按 `i`：进入「编辑模式」，左下角出现 `-- INSERT --`，这时才能打字/粘贴。粘贴用鼠标右键（或 FinalShell 的粘贴功能），也可以一行一行手动敲。
   - 改完按 `Esc`：退出编辑模式，左下角的 `-- INSERT --` 消失。
   - 然后敲 `:wq` 回车：保存并退出。敲 `:q!` 回车：不保存、直接退出（改乱了想重来用这个）。
   - 改错一行想删掉：按 `Esc` 回普通模式，光标移到那一行，按两次 `d`（`dd`）删整行；按 `u` 是撤销上一步。
4. **分清两种提示符**：`[root@...]#` 是 shell，敲的是 Linux 命令；`mysql>` 是 MySQL 里面，敲的是 SQL，每句以分号 `;` 结尾。敲错地方必然报错，先看提示符再敲。
5. **每步都看结果再往下**。文中每步都写了「正常看到什么」，对不上就停在那一步排查，不要硬往下做。

## 一步步做

### 第 1 步：给三台机器写主从配置（逐台手动改 /etc/my.cnf）

**干什么**：告诉每台 MySQL 自己的编号、开启日志、开启 GTID。

三台要加的内容只有 `server-id` 一行不一样：.100 写 100，.101 写 101，.102 写 102（用 IP 尾数，好记）。下面逐台给出整段，你在哪台就粘贴哪台的那段，别粘错。

#### 1.1 先做 .100

1. 点 FinalShell 顶部 192.168.9.100 的标签，敲 `hostname -I` 确认输出是 192.168.9.100。
2. 先备份原文件，改坏了能还原：

   ```bash
   cp /etc/my.cnf /etc/my.cnf.bak
   ls -l /etc/my.cnf.bak
   ```

   正常看到备份文件列出来、大小不是 0。
3. 打开配置文件：`vim /etc/my.cnf` 回车。
4. 按 `Shift+G` 跳到文件末尾，再按 `o`（在最后一行下面新开一行，并自动进入编辑模式；左下角出现 `-- INSERT --`）。
5. 把下面这整段粘贴（或逐行敲）进去，这是 **.100 专用的**：

   ```ini
   [mysqld]
   server-id=100
   log-bin=mysql-bin
   binlog-format=ROW
   gtid-mode=ON
   enforce-gtid-consistency=ON
   log-slave-updates=ON
   relay-log=relay-bin
   master-info-repository=TABLE
   relay-log-info-repository=TABLE
   ```

6. 按 `Esc`，敲 `:wq` 回车，保存退出。
7. 验证写进去了：`tail -n 12 /etc/my.cnf` 回车，正常看到文件最后就是刚加的这段，`server-id=100`。如果发现粘错/粘重了，重新 `vim /etc/my.cnf`，用 `dd` 删掉多余的行，再 `:wq`。

#### 1.2 再做 .101

1. 点 FinalShell 顶部 192.168.9.101 的标签，敲 `hostname -I` 确认输出是 192.168.9.101。
2. 备份：

   ```bash
   cp /etc/my.cnf /etc/my.cnf.bak
   ls -l /etc/my.cnf.bak
   ```
3. `vim /etc/my.cnf` 回车，按 `Shift+G` 到文件末尾，按 `o` 新开一行进入编辑模式。
4. 粘贴 **.101 专用的**这段（注意 server-id 是 101）：

   ```ini
   [mysqld]
   server-id=101
   log-bin=mysql-bin
   binlog-format=ROW
   gtid-mode=ON
   enforce-gtid-consistency=ON
   log-slave-updates=ON
   relay-log=relay-bin
   master-info-repository=TABLE
   relay-log-info-repository=TABLE
   ```

5. 按 `Esc`，敲 `:wq` 回车保存退出。
6. `tail -n 12 /etc/my.cnf` 验证，确认最后一行段里是 `server-id=101`。

#### 1.3 最后做 .102

1. 点 FinalShell 顶部 192.168.9.102 的标签，敲 `hostname -I` 确认输出是 192.168.9.102。
2. 备份：

   ```bash
   cp /etc/my.cnf /etc/my.cnf.bak
   ls -l /etc/my.cnf.bak
   ```
3. `vim /etc/my.cnf` 回车，按 `Shift+G` 到文件末尾，按 `o` 新开一行进入编辑模式。
4. 粘贴 **.102 专用的**这段（注意 server-id 是 102）：

   ```ini
   [mysqld]
   server-id=102
   log-bin=mysql-bin
   binlog-format=ROW
   gtid-mode=ON
   enforce-gtid-consistency=ON
   log-slave-updates=ON
   relay-log=relay-bin
   master-info-repository=TABLE
   relay-log-info-repository=TABLE
   ```

5. 按 `Esc`，敲 `:wq` 回车保存退出。
6. `tail -n 12 /etc/my.cnf` 验证，确认是 `server-id=102`。

逐行解释（三台一样的部分）：

| 配置 | 意思 |
|---|---|
| `server-id` | 这台机器在复制关系里的编号，三台必须不同 |
| `log-bin=mysql-bin` | 开启 binlog（账本流水），主库靠它把改动告诉从库 |
| `binlog-format=ROW` | 按行记录改动，最准确 |
| `gtid-mode=ON` | 开启 GTID，每笔事务一个唯一编号 |
| `enforce-gtid-consistency=ON` | 强制 GTID 一致性，配合上一行 |
| `log-slave-updates=ON` | 从库把抄来的改动也写进自己的 binlog，切换时用得上 |
| `relay-log` | 从库存放待抄流水的中转文件 |
| 两个 `repository=TABLE` | 把复制进度存进表里，重启不丢 |

注意：改完配置文件 MySQL 不会立刻生效，要等第 3 步重启才生效，这一步先不用重启。

### 第 2 步：删掉克隆机的身份文件（逐台手动删，重要）

**干什么**：.101、.102 是克隆出来的，连 MySQL 的身份编号 `server_uuid` 都和 .100 一模一样。复制时三台身份相同会出问题，必须让克隆机重新生成。

`auto.cnf` 里存的就是 server_uuid，完整路径是 `/usr/local/mysql/data/auto.cnf`。删掉后 MySQL 下次启动会自己生成一个新的。三台都删最稳妥，逐台来：

#### 2.1 .100 上删

点 192.168.9.100 标签，`hostname -I` 确认后敲：

```bash
ls -l /usr/local/mysql/data/auto.cnf
rm /usr/local/mysql/data/auto.cnf
ls -l /usr/local/mysql/data/auto.cnf
```

第一条正常看到文件存在；第二条 `rm` 如果问 `remove ...?`，敲 `y` 回车确认；第三条正常报 `No such file or directory`，说明删干净了。

#### 2.2 .101 上删

点 192.168.9.101 标签，`hostname -I` 确认后敲同样三条：

```bash
ls -l /usr/local/mysql/data/auto.cnf
rm /usr/local/mysql/data/auto.cnf
ls -l /usr/local/mysql/data/auto.cnf
```

同样，`rm` 问确认就敲 `y`，最后一条报 `No such file or directory` 才算删掉。

#### 2.3 .102 上删

点 192.168.9.102 标签，`hostname -I` 确认后敲同样三条：

```bash
ls -l /usr/local/mysql/data/auto.cnf
rm /usr/local/mysql/data/auto.cnf
ls -l /usr/local/mysql/data/auto.cnf
```

三台都删完，再进第 3 步。

### 第 3 步：重启三台 MySQL（逐台手动重启）

配置改了、身份文件删了，都要重启 MySQL 才生效。逐台来，一台看到成功再切下一台：

1. 点 192.168.9.100 标签，敲：

   ```bash
   service mysql restart
   ```

   正常看到 `Shutting down MySQL.. SUCCESS!` 和 `Starting MySQL. SUCCESS!` 两行。如果 Starting 那行失败，多半是 /etc/my.cnf 刚加的段写错了，`tail -n 12 /etc/my.cnf` 检查那段有没有拼写错误。
2. 点 192.168.9.101 标签，敲 `service mysql restart`，同样看到 `Starting MySQL. SUCCESS!`。
3. 点 192.168.9.102 标签，敲 `service mysql restart`，同样看到 `Starting MySQL. SUCCESS!`。

顺手验证三台身份已经不一样了：分别在三个标签里连上 MySQL 查 UUID，把结果记下来对比。

在 .100 标签里敲：

```bash
/usr/local/mysql/bin/mysql -S /tmp/mysql.sock -uroot
```

提示符变成 `mysql>` 后敲：

```sql
show variables like 'server_uuid';
exit;
```

把查到的 UUID 记下来。然后切到 .101 标签、.102 标签，各敲一遍同样的连接命令和查询。正常结果：**三台的 UUID 互不相同**。如果还有两台一样，说明那台的 auto.cnf 没删掉或没重启，回到第 2 步重做那台。

### 第 4 步：在主库建复制账号（只在 .100 上做）

**干什么**：从库来抄数据要先登录主库，给它一个专用账号，权限只给复制。

1. 点 192.168.9.100 标签，`hostname -I` 确认是 .100（这一步只能在主库做，在从库做没用）。
2. 连 MySQL：

   ```bash
   /usr/local/mysql/bin/mysql -S /tmp/mysql.sock -uroot
   ```

   提示符变成 `mysql>`。
3. 下面三句 SQL **逐条敲、逐条回车**，每条正常回 `Query OK`：

   ```sql
   grant replication slave on *.* to 'repl'@'192.168.9.%' identified by '<your-password>';
   grant all privileges on *.* to 'mha'@'192.168.9.%' identified by '<your-password>' with grant option;
   flush privileges;
   ```

4. 敲 `exit;` 回车退出 MySQL，提示符变回 `[root@...]#`。

解释：`repl` 是复制账号，密码 `<your-password>`；`'192.168.9.%'` 表示允许 192.168.9 网段的机器用这个账号登录（% 是通配符）。`mha` 账号是下一篇 MHA 用的（密码 `<your-password>`，和下一篇配置文件里写的一致），先一起建好。`flush privileges` 是让权限立刻生效。

### 第 5 步：在两台从库上指向主库（.101、.102 分别手动做）

**干什么**：告诉从库「你的主库是 .100，用 repl 账号去抄」。

两台从库敲的 SQL 一模一样，但要**分别在各自的标签里敲一遍**，不能只敲一台。

#### 5.1 先做 .101

1. 点 192.168.9.101 标签，`hostname -I` 确认是 .101。
2. 连 MySQL：

   ```bash
   /usr/local/mysql/bin/mysql -S /tmp/mysql.sock -uroot
   ```
3. 提示符变成 `mysql>` 后，下面几句**逐条敲、逐条回车**。`change master to` 那句比较长，可以整段粘贴，它以分号结尾才执行：

   ```sql
   stop slave;
   reset slave all;
   change master to
     master_host='192.168.9.100',
     master_user='repl',
     master_password='<your-password>',
     master_auto_position=1;
   start slave;
   ```

   每条正常回 `Query OK`。如果 `stop slave;` 报没有从库之类的提示，不用慌，继续往下敲后面的。
4. 敲完先别退出，紧接着查状态：

   ```sql
   show slave status\G
   ```

   正常看到 `Slave_IO_Running: Yes` 和 `Slave_SQL_Running: Yes`，`Last_IO_Error` 和 `Last_SQL_Error` 两行是空的。如果 IO 是 `Connecting`，等几秒再敲一遍 `show slave status\G`；如果 IO 是 `No` 且 Last_IO_Error 有报错文字，把报错记下来排查（常见是主库账号密码不对、或 .100 的 MySQL 没启动）。
5. 两个 Yes 都确认后，敲 `exit;` 退出。

#### 5.2 再做 .102

1. 点 192.168.9.102 标签，`hostname -I` 确认是 .102。
2. 连 MySQL：

   ```bash
   /usr/local/mysql/bin/mysql -S /tmp/mysql.sock -uroot
   ```
3. 在 `mysql>` 下逐条敲和 .101 完全一样的一组：

   ```sql
   stop slave;
   reset slave all;
   change master to
     master_host='192.168.9.100',
     master_user='repl',
     master_password='<your-password>',
     master_auto_position=1;
   start slave;
   ```
4. 查状态：

   ```sql
   show slave status\G
   ```

   同样确认 `Slave_IO_Running: Yes`、`Slave_SQL_Running: Yes`，两个 Error 行为空。
5. 敲 `exit;` 退出。

解释：`stop slave` 先停掉旧的复制；`reset slave all` 清掉旧配置；`change master to` 设置新主库地址和账号；`master_auto_position=1` 是 GTID 模式的关键——不用手动告诉从库从哪个位置开始抄，它自己按编号对齐；`start slave` 开始抄。

![主从搭建过程](images/mysql-replication-setup.jpg)

*这张图看什么：FinalShell 里在三台机器上执行配置和启动复制的过程。*

## 怎么验证做成功了

**验证一：看从库状态。** 在 .101、.102 上执行：

```sql
show slave status\G
```

看两行：`Slave_IO_Running: Yes` 和 `Slave_SQL_Running: Yes`。IO 线程负责从主库拉流水，SQL 线程负责把流水执行到本地，两个都是 Yes 才算通。`\G` 是让结果竖着显示，好读。

**验证二：真写一条数据。** 在主库 .100 执行：

```sql
create database ha_test;
create table ha_test.t1 (id int primary key auto_increment, msg varchar(50), ts timestamp default current_timestamp);
insert into ha_test.t1 (msg) values ('master-write-ok');
```

然后去 .101、.102 查：

```sql
select * from ha_test.t1;
```

两台从库都能查到 `master-write-ok` 这一行，就是成功了。我们实操时插入时间是 23:45:37，两台从库都同步到了。

![同步验证](images/mysql-sync-verified.jpg)

*这张图看什么：主库插入的数据在从库上查到了，说明复制通了。*

## 遇到的问题和怎么解决的

**问题 1：克隆机 server_uuid 相同。**
现象：三台机器查 `show variables like 'server_uuid'` 结果一模一样。
原因：.101、.102 是整机克隆，MySQL 数据目录一起复制了，身份文件也一样。
解决：删掉每台的 `/usr/local/mysql/data/auto.cnf` 再重启，MySQL 会重新生成唯一 UUID。这一步不做，复制会报错或行为异常。

**问题 2：连 MySQL 报 socket 错误。**
现象：直接敲 `mysql -uroot` 连不上。
原因：这套 MySQL 的 socket 不在默认位置，而在 `/tmp/mysql.sock`。
解决：命令带上 `-S /tmp/mysql.sock`。

**问题 3：初始状态主库没开 binlog、GTID 是关的。**
现象：查变量发现 `log_bin=0`、`gtid_mode=OFF`、`server_id=0`。
原因：二进制安装的默认配置没开复制功能。
解决：就是第 1 步追加的那段配置，重启后生效。

## 面试怎么讲

> 我在三台 CentOS 7 虚拟机上搭过一主两从的 MySQL GTID 复制。主库开启 binlog 和 GTID，从库用 master_auto_position 自动对齐位置。搭的时候遇到克隆机 server_uuid 相同的问题，删 auto.cnf 重新生成解决的。验证方法是主库写入、从库查到，并确认 Slave_IO 和 Slave_SQL 两个线程都是 Yes。主从的作用是数据冗余和读写分离，也是后面 MHA 自动切换的基础。

## 常用命令速查表

| 命令 | 干什么 |
|---|---|
| `service mysql start/stop/restart` | 启停 MySQL |
| `/usr/local/mysql/bin/mysql -S /tmp/mysql.sock -uroot` | 连 MySQL |
| `show slave status\G` | 看从库复制状态（看两个 Yes） |
| `show master status;` | 看主库当前 binlog 位置 |
| `stop slave; start slave;` | 停/启复制 |
| `show variables like 'server_uuid';` | 查机器身份编号 |

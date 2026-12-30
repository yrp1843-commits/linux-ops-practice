# 09 · MHA 自动故障切换

## 这个技术是干什么的，为什么要用它

上一篇主从复制解决了「数据有副本」，但还有个问题：**主库挂了怎么办？** 半夜主库宕机，从库数据再全，也没人把应用切过去，网站照样打不开，等运维爬起来手动切，黄花菜都凉了。

MHA 就是**自动接班的班长**。它平时盯着主库，主库一挂，它立刻做三件事：

1. 从从库里挑数据最新的一台，升成新主库；
2. 让其他从库改跟新主库；
3. 整个过程不用人动手，一两分钟内完成。

比喻：主库是值班的医生，从库是候诊的医生，MHA 是护士长——值班医生倒下了，护士长立刻安排下一位接诊，病人（网站）几乎感觉不到。

## 我们要做成什么样

```
   MHA manager（在 .100 上盯梢）
        │  每 3 秒 ping 一次主库
        ↓
   .100 主库 ──同步──> .101 从库（候选新主）
                  └──> .102 从库

   .100 挂掉后自动变成：
   .101 新主库 ──同步──> .102 从库
```

## 准备工作

- 先完成上一篇主从复制（一主两从，GTID 模式），并确认 .101、.102 的 `show slave status\G` 两个 Yes 都正常。主从不通，MHA 装了也白装。
- 三台机器都开机，FinalShell 里已经连上三台，顶部有三个标签页，分别对应 192.168.9.100、192.168.9.101、192.168.9.102。
- MHA 分两部分：`manager` 是班长，只装一台（我们装 .100）；`node` 是每台机器上的小助手，三台都装。版本 0.58。
- 两个安装包先下载到你自己的电脑上，文件名是：
  - `mha4mysql-node-0.58-0.el7.noarch.rpm`（三台都要）
  - `mha4mysql-manager-0.58-0.el7.noarch.rpm`（只要 .100）
- MHA 是 Perl 写的，需要 Perl 依赖包（第 2 步用 yum 逐台装）。
- 三台机器要能 SSH 免密互登（MHA 靠 SSH 指挥各台机器，第 4 步手动配）。

## 手动操作约定

这篇假设你自己坐在电脑前，一台一台手动做，不靠批量工具一键下发。先说清几条约定，后面每一步都按这个来：

1. **切换机器 = 点 FinalShell 顶部标签**。文中说「切到 .101」，就是点顶部写着 192.168.9.101 的那个标签（如果你的标签是主机名，就点对应那台的标签）。点完先敲 `hostname -I` 回车，看输出的 IP 是不是你要操作的那台，对不上就别敲命令，先切对标签。
2. **一台做完、验证完，再做下一台**。不要开 FinalShell 的同步输入/广播功能——三台要装的包、要写的内容不完全一样，广播会装错。
3. **改文件都用 vim 手动改**。vim 新手操作就记这几下：
   - `vim /etc/masterha/app1.cnf` 回车，打开文件（文件不存在时打开的是空白新文件，保存后才真正创建）。刚打开是「普通模式」，敲字母不是打字，是发命令。
   - 按 `i`：进入「编辑模式」，左下角出现 `-- INSERT --`，这时才能打字/粘贴。粘贴用鼠标右键（或 FinalShell 的粘贴功能），也可以一行一行手动敲。
   - 改完按 `Esc`：退出编辑模式。然后敲 `:wq` 回车保存退出；敲 `:q!` 回车是不保存直接退出（改乱了想重来用这个）。
   - 按 `Shift+G` 跳到文件最后一行；普通模式下 `dd` 删整行，`u` 撤销上一步。
4. **每步都看结果再往下**。文中每步都写了「正常看到什么」，对不上就停在那一步排查，不要硬往下做。yum、rpm 安装要等它跑完、提示符 `[root@...]#` 回来，再切下一台。

## 一步步做

### 第 1 步：把 MHA 安装包传到每台机器（逐台拖文件）

正常情况从 GitHub 下载两个 rpm 包。我们实操时虚拟机直连 GitHub 超时（DNS 解析都失败），所以包先在电脑上下载好，再逐台拖进虚拟机。目标位置统一放每台的 `/root` 目录。

#### 1.1 传到 .100（两个包都要）

1. 点 FinalShell 顶部 192.168.9.100 的标签，敲 `hostname -I` 确认是 .100，再敲 `cd /root` 回车。
2. 看 FinalShell 下半部分的文件列表，确认当前目录是 `/root`。把电脑上下载好的两个文件——`mha4mysql-node-0.58-0.el7.noarch.rpm` 和 `mha4mysql-manager-0.58-0.el7.noarch.rpm`——从 Windows 文件夹里**拖到 FinalShell 的文件列表区域**，等上传进度走完。
3. 在 .100 的终端里验证：

   ```bash
   ls -lh /root/*.rpm
   ```

   正常看到两个 rpm 文件都列出来，大小不是 0。

#### 1.2 传到 .101（只要 node 包）

1. 点 192.168.9.101 标签，`hostname -I` 确认后敲 `cd /root`。
2. 把 `mha4mysql-node-0.58-0.el7.noarch.rpm` 拖到 FinalShell 文件列表区域，等上传完成。
3. 验证：`ls -lh /root/*.rpm`，正常看到 node 包一个文件，大小不是 0。

#### 1.3 传到 .102（只要 node 包）

1. 点 192.168.9.102 标签，`hostname -I` 确认后敲 `cd /root`。
2. 把 `mha4mysql-node-0.58-0.el7.noarch.rpm` 拖到 FinalShell 文件列表区域，等上传完成。
3. 验证：`ls -lh /root/*.rpm`，正常看到 node 包一个文件，大小不是 0。

**拖文件不顺手时，用 scp 手动传（备选，二选一即可）**：先按 1.1 把两个包传到 .100，然后在 .100 的标签里逐台敲下面两条，把 node 包分别拷给 .101 和 .102：

```bash
scp /root/mha4mysql-node-0.58-0.el7.noarch.rpm root@192.168.9.101:/root/
scp /root/mha4mysql-node-0.58-0.el7.noarch.rpm root@192.168.9.102:/root/
```

这时 SSH 免密还没配（第 4 步才配），每条 scp 会先问 `Are you sure you want to continue connecting (yes/no)?`，敲 `yes` 回车；再问 .101/.102 的 root 密码，敲密码回车（敲的时候屏幕上不显示字符，是正常的）。传完分别切到 .101、.102 标签，敲 `ls -lh /root/*.rpm` 确认文件到了。

### 第 2 步：装 Perl 依赖（逐台 yum 安装）

三台都要装同一组 Perl 包，逐台敲、逐台等它跑完：

#### 2.1 .100 上装

点 192.168.9.100 标签，`hostname -I` 确认后敲：

```bash
yum install -y --disablerepo=centos-sclo* perl-Config-Tiny perl-Log-Dispatch perl-Parallel-ForkManager perl-DBD-MySQL
```

等它跑完，正常最后看到 `Complete!`，提示符回来。如果看到 `Nothing to do`，说明包已经装过了，也算正常，继续下一步。

#### 2.2 .101 上装

点 192.168.9.101 标签，`hostname -I` 确认后敲同一条：

```bash
yum install -y --disablerepo=centos-sclo* perl-Config-Tiny perl-Log-Dispatch perl-Parallel-ForkManager perl-DBD-MySQL
```

同样等到 `Complete!`（或 `Nothing to do`）再切下一台。

#### 2.3 .102 上装

点 192.168.9.102 标签，`hostname -I` 确认后敲同一条：

```bash
yum install -y --disablerepo=centos-sclo* perl-Config-Tiny perl-Log-Dispatch perl-Parallel-ForkManager perl-DBD-MySQL
```

同样等到 `Complete!`（或 `Nothing to do`）。

解释：`yum install -y` 装软件包，`-y` 是自动确认；`--disablerepo=centos-sclo*` 是禁用一个已经失效的软件源，不禁用 yum 会报错装不了（见问题部分）。

### 第 3 步：装 MHA（逐台 rpm 安装）

node 包三台都装，manager 包只在 .100 装。逐台来：

#### 3.1 .100 上装 node + manager（两个包）

点 192.168.9.100 标签，`hostname -I` 确认后，逐条敲：

```bash
rpm -ivh /root/mha4mysql-node-0.58-0.el7.noarch.rpm
rpm -ivh /root/mha4mysql-manager-0.58-0.el7.noarch.rpm
rpm -qa | grep mha
```

前两条正常看到进度条走到 100%。第三条验证，正常列出两行：`mha4mysql-node-0.58-...` 和 `mha4mysql-manager-0.58-...`。如果报 `already installed`，说明之前装过，不用重复装，继续即可。

#### 3.2 .101 上只装 node

点 192.168.9.101 标签，`hostname -I` 确认后敲：

```bash
rpm -ivh /root/mha4mysql-node-0.58-0.el7.noarch.rpm
rpm -qa | grep mha
```

验证正常只列出一行 `mha4mysql-node-0.58-...`（.101 不装 manager，没有 manager 那行是对的）。

#### 3.3 .102 上只装 node

点 192.168.9.102 标签，`hostname -I` 确认后敲：

```bash
rpm -ivh /root/mha4mysql-node-0.58-0.el7.noarch.rpm
rpm -qa | grep mha
```

验证正常只列出一行 `mha4mysql-node-0.58-...`。

`rpm -ivh`：i 是安装，v 显示过程，h 显示进度条。注意：如果第 1 步 `ls -lh /root/*.rpm` 看到的文件名和这里写的不一样（比如你下载时改过名），命令里的文件名要改成你实际看到的那个。

### 第 4 步：配三台 SSH 互信（手动复制公钥，逐台粘贴）

**干什么**：让三台机器之间不用密码就能互相登录，MHA 才能指挥它们。

原理一句话：每台生成一对钥匙，把公钥（锁）发到其他机器上，以后拿私钥（钥匙）就能开门，不用输密码。

这一步分三小步：先逐台生成钥匙，再把三台公钥抄下来汇总，最后逐台把三行公钥粘进 `authorized_keys` 文件。

#### 4.1 逐台生成钥匙

在 .100 标签里敲（先 `hostname -I` 确认）：

```bash
ssh-keygen -t rsa -N '' -f /root/.ssh/id_rsa
```

正常看到一串生成过程和一个随机图案，最后提示符回来。`-N ''` 表示钥匙不设密码。如果它问 `Overwrite (y/n)?`，说明钥匙以前生成过，敲 `n` 回车，不要覆盖，旧的照样能用。

然后切到 .101 标签，敲同一条：

```bash
ssh-keygen -t rsa -N '' -f /root/.ssh/id_rsa
```

再切到 .102 标签，敲同一条：

```bash
ssh-keygen -t rsa -N '' -f /root/.ssh/id_rsa
```

三台都生成完（或确认已有）再往下。

#### 4.2 把三台公钥抄下来汇总

公钥就是一行很长的文字，以 `ssh-rsa` 开头。逐台把它显示出来，复制到电脑的记事本里，并标好是哪台的：

1. 点 .100 标签，敲：

   ```bash
   cat ~/.ssh/id_rsa.pub
   ```

   屏幕上出现一整行 `ssh-rsa AAAA...... root@主机名`。用鼠标选中这一整行复制（行很长会自动折行显示，但它其实是一行，要从 `ssh-rsa` 一直选到行尾），粘贴到记事本，前面标上「.100 的」。
2. 点 .101 标签，敲 `cat ~/.ssh/id_rsa.pub`，同样复制整行，粘贴到记事本，标上「.101 的」。
3. 点 .102 标签，敲 `cat ~/.ssh/id_rsa.pub`，同样复制整行，粘贴到记事本，标上「.102 的」。

现在记事本里应该有三行公钥，每行一个来源。**复制时不要漏字、不要在中间按回车**，少一个字符这把锁就废了。

#### 4.3 逐台把三行公钥粘进 authorized_keys

三台的 `~/.ssh/authorized_keys` 文件里都要有**同样三行**（.100、.101、.102 的公钥各一行），这样任意两台之间都能免密登录。

先做 .100：

1. 点 .100 标签，`hostname -I` 确认后敲：

   ```bash
   mkdir -p ~/.ssh
   chmod 700 ~/.ssh
   vim ~/.ssh/authorized_keys
   ```

   `mkdir -p` 是确保 .ssh 目录存在，`chmod 700` 是把目录权限收紧（权限太宽 SSH 会拒绝）。vim 打开 authorized_keys（不存在就是空白新文件）。
2. 按 `i` 进入编辑模式（左下角出现 `-- INSERT --`）。从记事本里逐行复制三行公钥，逐行粘贴进来，**每行公钥占单独一行**，粘完一行按一次回车再粘下一行：

   ```
   第 1 行：.100 的公钥（ssh-rsa AAAA...... 一整行）
   第 2 行：.101 的公钥（ssh-rsa AAAA...... 一整行）
   第 3 行：.102 的公钥（ssh-rsa AAAA...... 一整行）
   ```

   公钥很长，粘贴后在屏幕上折成好几行显示是正常的，只要你没在中间按回车，它就是一行。如果文件里原本已经有内容，不要删旧的，把这三行加在后面即可（重复行不影响使用）。
3. 按 `Esc`，敲 `:wq` 回车，保存退出。
4. 收紧文件权限并验证：

   ```bash
   chmod 600 ~/.ssh/authorized_keys
   cat ~/.ssh/authorized_keys
   wc -l ~/.ssh/authorized_keys
   ```

   `chmod 600` 是只允许 root 自己读写，权限太宽 SSH 会拒绝使用这个文件。`cat` 正常看到三行 `ssh-rsa` 开头的公钥；`wc -l` 正常输出行数是 3（文件里原本有旧内容的话会大于 3，也正常）。

再做 .101（和 .100 一模一样的三行，逐条来）：

1. 点 .101 标签，`hostname -I` 确认是 .101 后敲：

   ```bash
   mkdir -p ~/.ssh
   chmod 700 ~/.ssh
   vim ~/.ssh/authorized_keys
   ```
2. 按 `i` 进入编辑模式，从记事本逐行粘贴同样的三行公钥（第 1 行 .100 的、第 2 行 .101 的、第 3 行 .102 的，每行占单独一行）。
3. 按 `Esc`，敲 `:wq` 回车保存退出。
4. 验证：

   ```bash
   chmod 600 ~/.ssh/authorized_keys
   cat ~/.ssh/authorized_keys
   wc -l ~/.ssh/authorized_keys
   ```

   正常看到三行 `ssh-rsa` 公钥，`wc -l` 输出 3（有旧内容则大于 3）。

再做 .102（还是同样的三行，逐条来）：

1. 点 .102 标签，`hostname -I` 确认是 .102 后敲：

   ```bash
   mkdir -p ~/.ssh
   chmod 700 ~/.ssh
   vim ~/.ssh/authorized_keys
   ```
2. 按 `i` 进入编辑模式，从记事本逐行粘贴同样的三行公钥（第 1 行 .100 的、第 2 行 .101 的、第 3 行 .102 的，每行占单独一行）。
3. 按 `Esc`，敲 `:wq` 回车保存退出。
4. 验证：

   ```bash
   chmod 600 ~/.ssh/authorized_keys
   cat ~/.ssh/authorized_keys
   wc -l ~/.ssh/authorized_keys
   ```

   正常看到三行 `ssh-rsa` 公钥，`wc -l` 输出 3（有旧内容则大于 3）。

#### 4.4 验证免密登录通了

在 .100 标签里逐条敲，测试从 .100 登录另外两台：

```bash
ssh root@192.168.9.101 hostname -I
ssh root@192.168.9.102 hostname -I
```

第一次连某台会问 `Are you sure you want to continue connecting (yes/no)?`，敲 `yes` 回车。正常结果：**不问密码**，直接输出对方的 IP（192.168.9.101 / 192.168.9.102）。如果还问密码，说明那台的 authorized_keys 没粘对，回到 4.3 检查那台的三行公钥和 `chmod 600`。

再切到 .101 标签测一次回连：

```bash
ssh root@192.168.9.100 hostname -I
ssh root@192.168.9.102 hostname -I
```

同样不问密码、输出对方 IP，就是互信配通了。

### 第 5 步：写 MHA 配置文件（只在 .100 上用 vim 写）

配置文件只在 manager 所在的 .100 上写一份，其他两台不用写。

1. 点 192.168.9.100 标签，`hostname -I` 确认是 .100。
2. 先建好配置目录和日志目录：

   ```bash
   mkdir -p /etc/masterha
   mkdir -p /var/log/masterha/app1
   ls -ld /etc/masterha /var/log/masterha/app1
   ```

   `mkdir -p` 是「目录不存在就建，已存在也不报错」。`ls -ld` 正常把两个目录都列出来。
3. 打开配置文件：

   ```bash
   vim /etc/masterha/app1.cnf
   ```

   文件不存在时打开的是空白页，这是正常的。
4. 按 `i` 进入编辑模式（左下角出现 `-- INSERT --`），把下面整段粘贴（或逐行敲）进去，一字不改：

   ```ini
   [server default]
   manager_workdir=/var/log/masterha/app1
   manager_log=/var/log/masterha/app1/manager.log
   remote_workdir=/tmp
   user=mha
   password=<your-password>
   repl_user=repl
   repl_password=<your-password>
   ssh_user=root
   ping_interval=3

   [server1]
   hostname=192.168.9.100
   candidate_master=1

   [server2]
   hostname=192.168.9.101
   candidate_master=1

   [server3]
   hostname=192.168.9.102
   ```

5. 按 `Esc`，敲 `:wq` 回车，保存退出。
6. 验证写对了：`cat /etc/masterha/app1.cnf` 回车，逐行对照上面的内容，特别看三处：`password=<your-password>`、`repl_password=<your-password>`、三个 hostname 分别是 .100/.101/.102。发现写错就重新 `vim /etc/masterha/app1.cnf` 改，改完 `:wq`。

解释：`user/password` 是 MHA 连 MySQL 用的账号（上一篇建的 mha 账号，密码 <your-password>）；`repl_user` 是复制账号；`ping_interval=3` 是每 3 秒检查一次主库死活；`candidate_master=1` 表示这台可以被选为新主库（.100 和 .101 都标了，.102 不标，意思是优先让 .101 接班）。

### 第 6 步：检查配置对不对（只在 .100 上敲）

还在 .100 标签里（不在 .100 就先点 192.168.9.100 标签并 `hostname -I` 确认），逐条敲：

```bash
masterha_check_ssh --conf=/etc/masterha/app1.cnf
masterha_check_repl --conf=/etc/masterha/app1.cnf
```

第一条查 SSH 通不通，正常最后看到类似 `All SSH connection tests passed successfully` 的字样。第二条查复制健康不健康，正常看到 `MySQL Replication Health is OK`。有几个 warning 说没定义切换脚本，那是可选的通知脚本，不影响切换，可以忽略。如果 check_ssh 报错，先回第 4.4 步手动 ssh 测一遍是哪台不通；如果 check_repl 报错，先去 .101、.102 查 `show slave status\G` 两个 Yes 还在不在。

![MHA 检查通过](images/mha-check-passed.jpg)

*这张图看什么：检查命令输出 Health is OK，说明 SSH 和复制都通。*

### 第 7 步：启动 MHA 盯梢（只在 .100 上敲）

还在 .100 标签里，逐条敲：

```bash
mkdir -p /var/log/masterha/app1
nohup masterha_manager --conf=/etc/masterha/app1.cnf --remove_dead_master_conf --ignore_last_failover > /var/log/masterha/app1/nohup.log 2>&1 &
masterha_check_status --conf=/etc/masterha/app1.cnf
```

第一条再确认一遍日志目录存在（第 5 步建过，重复敲没副作用）。第二条是启动 manager 放到后台跑，敲完立刻回到提示符是正常的。第三条查状态，正常显示 running、PING OK、当前主库是 .100。想实时看它在干什么，敲 `tail -f /var/log/masterha/app1/manager.log`，看完按 `Ctrl+C` 退出查看（不会停掉 MHA 本身）。

解释：`nohup ... &` 是让它在后台一直跑，关掉终端也不停；`--remove_dead_master_conf` 是切换后把死掉的主库从配置里删掉；`--ignore_last_failover` 是忽略上次切换记录，允许再次切换。

## 怎么验证做成功了

**模拟主库故障**：在 .100 上停掉 MySQL：

```bash
service mysql stop
```

然后看 MHA 日志 `/var/log/masterha/app1/manager.log`，应该依次出现：主库 down、开始自动切换、选中 .101 为新主、.102 改跟 .101、切换成功。

![MHA 自动切换](images/mha-auto-failover.jpg)

*这张图看什么：日志里 Selected .101 as new master 和 failover completed successfully，切换成功。*

**再验证数据**：在新主 .101 写入一条，再去 .102 查：

```sql
-- .101 执行
insert into ha_test.t1 (msg) values ('12345');
-- .102 执行
select * from ha_test.t1;
```

.102 能查到 12345，说明新主从关系也通了。我们实操就是这么验证的。

![切换后验证](images/mha-after-failover.jpg)

*这张图看什么：新主写入的 12345 在 .102 上同步到了。*

**最后把旧主恢复成从库**：.100 的 MySQL 重新启动，改成跟随新主 .101：

```bash
service mysql start
```

```sql
stop slave;
reset slave all;
change master to master_host='192.168.9.101', master_user='repl',
  master_password='<your-password>', master_auto_position=1;
start slave;
```

这样又恢复成一主两从（主 .101，从 .100 和 .102），集群完整。

注意：MHA 切换一次后 manager 进程会自己退出，这是它的一次性设计。想继续监控新拓扑，要改配置后重新启动 manager。

## 遇到的问题和怎么解决的

**问题 1：虚拟机下载不了 MHA 包。**
现象：虚拟机里访问 GitHub 超时，DNS 解析都失败。
原因：虚拟机网络出不去或 DNS 有问题。
解决：换个地方下载好包，传到电脑，再用 FinalShell 拖进虚拟机。运维常态：包不一定要在目标机器上下载，能传进去就行。

**问题 2：yum 装依赖报错。**
现象：yum 直接报错，装不了 Perl 包。
原因：系统里有个 centos-sclo 软件源已经失效，yum 一碰它就失败。
解决：命令加 `--disablerepo=centos-sclo*` 跳过失效源。CentOS 7 已停止维护，很多源失效，这个参数后面装 Redis 时还会用到。

**问题 3：检查时有 warning。**
现象：`masterha_check_repl` 提示 shutdown_script、master_ip_failover_script 未定义。
原因：这些是可选的通知/切 IP 脚本，没配就警告。
解决：不用管，看到 Health is OK 就可以继续。生产环境一般会配切 VIP 的脚本，让应用无感知。

## 面试怎么讲

> 主从搭好后我又部署了 MHA 做自动故障切换：manager 在 .100，三台都装 node，配了 SSH 互信和候选主库。然后模拟故障停掉主库 MySQL，MHA 自动把 .101 提升为新主、.102 改跟新主，我在新主写入验证了同步，最后把旧主恢复为新主的从库。MHA 的价值是主库故障时不用人工介入，分钟级恢复写入。踩过的坑有 CentOS 7 失效源要禁用、安装包要离线传。

## 常用命令速查表

| 命令 | 干什么 |
|---|---|
| `masterha_check_ssh --conf=/etc/masterha/app1.cnf` | 查 SSH 互通 |
| `masterha_check_repl --conf=/etc/masterha/app1.cnf` | 查复制健康 |
| `masterha_check_status --conf=/etc/masterha/app1.cnf` | 查 manager 状态 |
| `tail -f /var/log/masterha/app1/manager.log` | 实时看切换日志 |
| `service mysql stop` | 模拟主库故障 |

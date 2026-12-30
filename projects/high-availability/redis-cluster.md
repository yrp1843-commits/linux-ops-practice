# 10 · Redis 集群

## 这个技术是干什么的，为什么要用它

Redis 是内存缓存：把常用数据放在内存里，读起来比查数据库快几十倍。网站首页的热门数据、登录状态、排行榜，常用 Redis 存。

单台 Redis 有两个问题：内存有限，数据多了装不下；机器挂了，缓存全没。**Redis 集群**就是把多台 Redis 组成一个团队，分工合作：

比喻成**分工的仓库**：全部货物按编号分成 16384 个格子（叫槽位 slot），三个仓库各管一段编号。查东西时先算编号在哪个仓库，直接去那个仓库拿。每个仓库还有一个备份仓库，主仓库着火了，备份仓库立刻顶上，货物不丢。

所以集群解决两件事：**容量**（多台分担数据）和**高可用**（主节点挂了从节点顶上）。

## 我们要做成什么样

三台机器，每台跑两个 Redis 节点（6379 和 6380 端口），共 6 个节点：3 个主节点管槽位，3 个从节点做备份，而且从节点和它的主节点不在同一台机器上（机器整台挂了备份还在）。

```
.100:6379 主（槽 0-5460）      ← 备份是 .101:6380
.101:6379 主（槽 5461-10922）  ← 备份是 .102:6380
.102:6379 主（槽 10923-16383） ← 备份是 .100:6380
```

## 手动操作约定

这篇按「你自己坐在电脑前，一台一台手动做」来写，不用 Ansible 批量代替，也不用一键脚本。每一步都写清在哪台机器做，照着顺序走，不要跳步：

- **切换机器**：FinalShell 顶部有三个连接标签，分别对应 192.168.9.100、192.168.9.101、192.168.9.102（下文简写 .100 / .101 / .102）。做哪台就先点哪个标签；标签名字如果不是 IP，就看标签或窗口标题里显示的 IP，认准了再敲命令。敲之前先看一眼提示符，确认自己在哪台——三台命令长得很像，最容易在错的机器上重复做。
- **用 vim 写文件**：命令都是 `vim 完整路径`。文件不存在时，vim 会直接新建一个空文件（底部可能显示 `[New File]`），不用提前 `touch`。进 vim 后按下面的顺序操作：
  1. 按 `i` 进入编辑模式，左下角出现 `-- INSERT --`；
  2. 把文档里给的完整内容逐行敲进去（也可以从文档复制、在 FinalShell 里右键粘贴，粘完逐行核对一遍，特别看 IP 和端口有没有串台）；
  3. 按 `Esc` 退出编辑模式，`-- INSERT --` 消失；
  4. 输入 `:wq` 再按回车，保存并退出，回到命令行。
  - 如果敲错了想全部重来：按 `Esc`，输入 `:q!` 回车，不保存退出，重新 `vim` 打开再写。
  - vim 里移动光标用方向键就行；不要在编辑模式里乱按，普通模式下按错字母可能删字。
- **保存后才生效**：vim 保存只是把文件写到硬盘，Redis 不会自动读新配置。必须再执行文档里写的启动命令（`redis-server 配置文件路径`），配置才生效。
- **每步看结果**：每步末尾都写了「在哪看、正常看到什么」。没看到预期结果就停在这一步排查，不要带着问题往下做，集群后面几步依赖前面全部正常。

## 准备工作

- 三台 CentOS 7.9 都开着，FinalShell 里三个标签都能连上、能敲命令。
- 先确认三台网络互通。点 .100 标签，敲：

```bash
ping -c 3 192.168.9.101
ping -c 3 192.168.9.102
```

正常看到 `64 bytes from 192.168.9.101: ...` 三行，最后 `0% packet loss`。不通先查虚拟机网络，不要往下做。

- Redis 用 yum 装，版本 3.2.12。集群功能 3.0 就有了，够用，不用自己编译。
- 准备一个记事本（电脑上新建一个 txt 就行），第 5 步要抄 3 个节点的 ID 用，先放手边。

## 一步步做

### 第 1 步：三台逐台装 Redis

三台都要装，一台一台来，装完一台再切下一台。

**先点 .100 标签**，敲：

```bash
yum install -y --disablerepo=centos-sclo* redis
redis-server --version
```

`--disablerepo=centos-sclo*` 是跳过那个已经失效的软件源，不加会报错（见问题 1）。yum 跑完、提示符回来后，第二条正常看到版本号 `Redis server v=3.2.12 ...`。

**再点 .101 标签**，把上面两条原样敲一遍，同样看到 `v=3.2.12`。

**最后点 .102 标签**，再敲一遍，同样看到 `v=3.2.12`。三台都确认过版本号，才进下一步。

### 第 2 步：每台建两个目录、写两份配置、起两个节点

**干什么**：每台机器上跑两个 Redis 节点，6379 和 6380。目录规划：`/data/redis/6379/` 和 `/data/redis/6380/`，配置、数据、日志都放各自目录，互不干扰。

6 份配置下面逐份列全。它们只有 4 行不同：`port`、`bind`（本机 IP）、`dir`、`logfile`，其余行完全一样。照着你正在做的那台、那个端口的那一份敲，不要自己改数字。

逐行意思（先看懂再敲）：

| 配置 | 意思 |
|---|---|
| `port` | 监听端口，6379 或 6380 |
| `bind` | 绑本机 IP，其他机器才能连进来组集群 |
| `protected-mode no` | 关保护模式，否则外机连不上 |
| `daemonize yes` | 后台运行，敲完命令提示符能回来 |
| `dir` | 数据文件放哪 |
| `dbfilename dump.rdb` | 数据快照文件名 |
| `appendonly yes` | 开 AOF 持久化，重启数据不丢 |
| `cluster-enabled yes` | **开集群模式**，最关键一行，漏了就不是集群节点 |
| `cluster-config-file nodes.conf` | 集群状态文件，Redis 自己维护，别手动改 |
| `cluster-node-timeout 5000` | 节点 5 秒没回应就判定故障 |

#### 2.1 在 .100 上做（点 .100 标签）

先建两个目录：

```bash
mkdir -p /data/redis/6379
mkdir -p /data/redis/6380
```

写 6379 的配置，新文件直接 vim 路径新建：

```bash
vim /data/redis/6379/redis.conf
```

按 `i`，敲入下面完整内容（注意 `bind` 是 .100）：

```ini
port 6379
bind 192.168.9.100
protected-mode no
daemonize yes
dir /data/redis/6379
dbfilename dump.rdb
appendonly yes
cluster-enabled yes
cluster-config-file nodes.conf
cluster-node-timeout 5000
logfile /data/redis/6379/redis.log
```

按 `Esc`，输入 `:wq` 回车保存退出。

再写 6380 的配置：

```bash
vim /data/redis/6380/redis.conf
```

按 `i`，敲入（`port`、`dir`、`logfile` 换成 6380，`bind` 还是 .100）：

```ini
port 6380
bind 192.168.9.100
protected-mode no
daemonize yes
dir /data/redis/6380
dbfilename dump.rdb
appendonly yes
cluster-enabled yes
cluster-config-file nodes.conf
cluster-node-timeout 5000
logfile /data/redis/6380/redis.log
```

`Esc` → `:wq` 回车。

保存完启动两个节点（还是在 .100 标签里）：

```bash
redis-server /data/redis/6379/redis.conf
redis-server /data/redis/6380/redis.conf
```

因为配置里 `daemonize yes`，命令敲完提示符立刻回来，没有输出是正常的。然后探活：

```bash
redis-cli -h 192.168.9.100 -p 6379 ping
redis-cli -h 192.168.9.100 -p 6380 ping
```

两条都回 `PONG`，说明 .100 的两个节点活了。没回 PONG 先看日志：`cat /data/redis/6379/redis.log`，多半是配置敲错行。

#### 2.2 在 .101 上做（点 .101 标签）

建目录：

```bash
mkdir -p /data/redis/6379
mkdir -p /data/redis/6380
```

写 6379 配置：

```bash
vim /data/redis/6379/redis.conf
```

按 `i` 敲入（`bind` 这次是 .101，其余和 .100 的 6379 一样）：

```ini
port 6379
bind 192.168.9.101
protected-mode no
daemonize yes
dir /data/redis/6379
dbfilename dump.rdb
appendonly yes
cluster-enabled yes
cluster-config-file nodes.conf
cluster-node-timeout 5000
logfile /data/redis/6379/redis.log
```

`Esc` → `:wq` 回车。

写 6380 配置：

```bash
vim /data/redis/6380/redis.conf
```

按 `i` 敲入：

```ini
port 6380
bind 192.168.9.101
protected-mode no
daemonize yes
dir /data/redis/6380
dbfilename dump.rdb
appendonly yes
cluster-enabled yes
cluster-config-file nodes.conf
cluster-node-timeout 5000
logfile /data/redis/6380/redis.log
```

`Esc` → `:wq` 回车。

启动并探活（在 .101 标签里）：

```bash
redis-server /data/redis/6379/redis.conf
redis-server /data/redis/6380/redis.conf
redis-cli -h 192.168.9.101 -p 6379 ping
redis-cli -h 192.168.9.101 -p 6380 ping
```

两条都回 `PONG` 才算 .101 完成。

#### 2.3 在 .102 上做（点 .102 标签）

建目录：

```bash
mkdir -p /data/redis/6379
mkdir -p /data/redis/6380
```

写 6379 配置：

```bash
vim /data/redis/6379/redis.conf
```

按 `i` 敲入（`bind` 是 .102）：

```ini
port 6379
bind 192.168.9.102
protected-mode no
daemonize yes
dir /data/redis/6379
dbfilename dump.rdb
appendonly yes
cluster-enabled yes
cluster-config-file nodes.conf
cluster-node-timeout 5000
logfile /data/redis/6379/redis.log
```

`Esc` → `:wq` 回车。

写 6380 配置：

```bash
vim /data/redis/6380/redis.conf
```

按 `i` 敲入：

```ini
port 6380
bind 192.168.9.102
protected-mode no
daemonize yes
dir /data/redis/6380
dbfilename dump.rdb
appendonly yes
cluster-enabled yes
cluster-config-file nodes.conf
cluster-node-timeout 5000
logfile /data/redis/6380/redis.log
```

`Esc` → `:wq` 回车。

启动并探活（在 .102 标签里）：

```bash
redis-server /data/redis/6379/redis.conf
redis-server /data/redis/6380/redis.conf
redis-cli -h 192.168.9.102 -p 6379 ping
redis-cli -h 192.168.9.102 -p 6380 ping
```

两条都回 `PONG`。到这里 6 个节点全部活着，但它们还互不相识。

![六个节点启动](images/redis-six-nodes-started.jpg)

*这张图看什么：三台机器两个端口都回 PONG，6 个节点都活着。*

### 第 3 步：让 6 个节点互相认识（meet）

**干什么**：节点刚启动时互不相识，要介绍它们认识，组成一个集群。认识会互相传播（八卦协议），所以只需把其他 5 个节点逐个介绍给一个节点，全集群就都认识了，不用每台都敲。

**全程只在 .100 标签里敲**，下面 5 条一条一条敲，每条回 `OK` 再敲下一条：

```bash
redis-cli -h 192.168.9.100 -p 6379 cluster meet 192.168.9.100 6380
redis-cli -h 192.168.9.100 -p 6379 cluster meet 192.168.9.101 6379
redis-cli -h 192.168.9.100 -p 6379 cluster meet 192.168.9.101 6380
redis-cli -h 192.168.9.100 -p 6379 cluster meet 192.168.9.102 6379
redis-cli -h 192.168.9.100 -p 6379 cluster meet 192.168.9.102 6380
```

读法：`cluster meet IP 端口` 就是「去认识这个节点」。命令连的是 .100:6379（`-h` 和 `-p` 指定），后面是要介绍给它的节点。

等几秒（信息传播要时间），还是在 .100 标签里看节点列表：

```bash
redis-cli -h 192.168.9.100 -p 6379 cluster nodes
```

正常看到 6 行，每行一个节点，第二列能看到 6 个 `IP:端口` 组合齐全（.100/.101/.102 各两个端口）。少于 6 行就等几秒再敲一次这条，还少说明某条 meet 没成功或那个节点没起，回去 ping 它。

### 第 4 步：分槽位

**干什么**：16384 个槽位分给 3 个主节点（每台的 6379），没分完集群不能用（状态是 fail）。这一步三台各敲一条，命令连的是哪台、槽位就分给哪台，所以要切标签。

**点 .100 标签**，把 0-5460 号槽分给 .100:6379：

```bash
redis-cli -h 192.168.9.100 -p 6379 cluster addslots $(seq 0 5460)
```

回 `OK`。解释：`seq 0 5460` 生成 0 到 5460 的数字序列（5461 个数字不可能手敲，这是唯一借用命令生成数字的地方），`$(...)` 把生成结果塞进命令；`cluster addslots` 是把这些槽位分配给当前连的节点。

**点 .101 标签**，把 5461-10922 号槽分给 .101:6379：

```bash
redis-cli -h 192.168.9.101 -p 6379 cluster addslots $(seq 5461 10922)
```

回 `OK`。

**点 .102 标签**，把 10923-16383 号槽分给 .102:6379：

```bash
redis-cli -h 192.168.9.102 -p 6379 cluster addslots $(seq 10923 16383)
```

回 `OK`。

**切回 .100 标签**查集群状态：

```bash
redis-cli -h 192.168.9.100 -p 6379 cluster info
```

看两行：`cluster_state:ok`（集群可用）、`cluster_slots_assigned:16384`（槽全分完）。刚分完可能还是 fail、数字不到 16384，那是槽位信息还在节点间传播，等几秒再敲一次这条就变 ok（见问题 2），别急着重做。

### 第 5 步：配从节点（交叉备份）

**干什么**：让三个 6380 节点分别做三个主节点的备份，且不在同一台机器：.101:6380 备份 .100:6379，.102:6380 备份 .101:6379，.100:6380 备份 .102:6379。任意一台机器整台挂掉，它上面的主节点在别的机器上有备份，能顶上。

配从节点要用主节点的 ID（40 位十六进制字符串），先查出来抄好。

**点 .100 标签**，敲：

```bash
redis-cli -h 192.168.9.100 -p 6379 cluster nodes
```

输出 6 行，每行长这样（ID 是示意，你的和这不一样）：

```
a1b2c3d4e5f6...（40位） 192.168.9.100:6379@16379 myself,master - 0 0 1 connected 0-5460
```

读法：**第一列是节点 ID，第二列是这个节点的 IP:端口**。按第二列对号，把三个 6379 主节点的 ID 抄到记事本里，标清是谁的：

```
.100:6379 的ID = （抄第二列是 192.168.9.100:6379 那行的第一列）
.101:6379 的ID = （抄第二列是 192.168.9.101:6379 那行的第一列）
.102:6379 的ID = （抄第二列是 192.168.9.102:6379 那行的第一列）
```

抄法：在 FinalShell 里用鼠标拖选那串 ID，右键复制，粘到记事本对应行。粘完数一下是不是 40 位、和屏幕上对不对得上——ID 抄错一位，replicate 就找不到主节点。注意别把 6380 节点的 ID 抄进来，要的是三个 6379 的。

然后三条 replicate 分别在三台上敲。命令连的是「要当从节点的那个节点」，后面跟它要备份的主节点 ID。把 `<...>` 整段（连尖括号）换成你记事本里抄的 ID：

**点 .101 标签**，让 .101:6380 做 .100:6379 的从节点：

```bash
redis-cli -h 192.168.9.101 -p 6380 cluster replicate <.100:6379的ID>
```

回 `OK`。

**点 .102 标签**，让 .102:6380 做 .101:6379 的从节点：

```bash
redis-cli -h 192.168.9.102 -p 6380 cluster replicate <.101:6379的ID>
```

回 `OK`。

**点 .100 标签**，让 .100:6380 做 .102:6379 的从节点：

```bash
redis-cli -h 192.168.9.100 -p 6380 cluster replicate <.102:6379的ID>
```

回 `OK`。如果报 `ERR Unknown node` 之类，就是 ID 抄错了，回到 cluster nodes 重新核对那一行。

最后还是在 .100 标签里确认配对：

```bash
redis-cli -h 192.168.9.100 -p 6379 cluster nodes
```

正常看到 6 行里 3 行带 `master`（三个 6379，后面跟着槽位范围）、3 行带 `slave`（三个 6380），slave 行里会显示它跟随的主节点 ID，对照记事本能对上交叉关系。再敲一次 `cluster info`，`cluster_state:ok` 保持不变，集群搭完。

![主从配对](images/redis-master-slave-pairing.jpg)

*这张图看什么：节点列表里 3 个 master、3 个 slave，配对完成。*

## 怎么验证做成功了

**验证一：读写数据。** 注意连集群要加 `-c` 参数（集群模式，会自动跳转到数据所在的节点）：

```bash
redis-cli -c -h 192.168.9.100 -p 6379 set name yrp
redis-cli -c -h 192.168.9.100 -p 6379 set city wuhan
redis-cli -c -h 192.168.9.101 -p 6379 get name
redis-cli -c -h 192.168.9.102 -p 6379 get city
```

从任意节点都能读到，说明数据按槽位正确分布、集群能自动路由。

**验证二：模拟主节点故障。** 停掉 .100:6379：

```bash
redis-cli -h 192.168.9.100 -p 6379 shutdown nosave
```

等十几秒（故障判定 5 秒 + 选举），查节点列表：它的从节点 .101:6380 应该已经变成 master。再读数据：

```bash
redis-cli -c -h 192.168.9.101 -p 6379 get name
```

还能读到 yrp，说明故障切换成功、数据没丢。

![故障升主](images/redis-failover-promoted.jpg)

*这张图看什么：停掉主节点后从节点升为 master，集群继续可用。*

**恢复**：把停掉的节点重新启动，它会自动以从节点身份回来：

```bash
redis-server /data/redis/6379/redis.conf
```

## 遇到的问题和怎么解决的

**问题 1：yum 装 Redis 报错。**
原因和解决同 MHA 那篇：失效源 centos-sclo，加 `--disablerepo=centos-sclo*`。

**问题 2：分完槽位 cluster_state 还是 fail。**
现象：addslots 都成功了，立刻查状态还是 fail、slots_assigned 不是 16384。
原因：槽位信息要在节点间传播，需要几秒。
解决：等几秒再查，就变 ok 了。别急着重做。

**问题 3：不加 -c 连集群读不到数据。**
现象：`redis-cli -h ... get name` 返回 MOVED 错误或读不到。
原因：数据在别的节点上，普通模式不会自动跳转。
解决：连集群永远加 `-c`。

## 面试怎么讲

> 我用三台机器每台两个节点搭了 Redis 3 主 3 从集群：cluster meet 组网、addslots 分 16384 个槽、replicate 交叉配从，保证主从不在同一台机器。验证时写入数据跨节点能读，又停掉一个主节点，从节点自动升主且数据可读。集群解决的是单机容量和高可用两个问题，槽位机制让数据均匀分布、客户端自动路由。

## 常用命令速查表

| 命令 | 干什么 |
|---|---|
| `redis-cli -h IP -p 端口 ping` | 探活，回 PONG |
| `redis-cli -c -h IP -p 6379 set/get 键` | 集群模式读写（记得 -c） |
| `cluster nodes` | 看所有节点和主从关系 |
| `cluster info` | 看集群状态（state 要是 ok） |
| `redis-cli -h IP -p 端口 shutdown nosave` | 停一个节点（模拟故障） |
| `redis-server /data/redis/6379/redis.conf` | 按配置启动节点 |

## 附录：脚本版对照（简短）

上面手动做的事，用脚本批量做就是：Ansible 对三台批量 yum 装 redis、按模板生成 6 份配置（变量只有 IP 和端口）、批量启动；meet、addslots、replicate 还是同样的 redis-cli 命令，只是写进脚本循环执行，ID 用脚本从 `cluster nodes` 输出里自动截取。手动版和脚本版的命令本体完全一样，区别只是谁来敲、敲几遍——先手动做通一遍理解每步，生产环境再上脚本批量。

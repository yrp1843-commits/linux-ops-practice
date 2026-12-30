# Prometheus 与 Grafana 监控

## 这个技术是干什么的，为什么要用它

先想一个场景：你管着 3 台服务器。有人问你「哪台 CPU 快满了？内存还剩多少？磁盘是不是要爆了？」你总不能一台一台登录上去敲命令看，而且敲命令只能看到「现在这一秒」，看不到「这一个小时是慢慢涨上去的，还是一下子冲上去的」。

这套东西就是解决这个的，它由三个零件组成，用大白话说：

- **Node Exporter（探头）**：装在每台被监控的机器上。它啥也不干，就是把这台机器的 CPU、内存、磁盘数据「挂」在一个网页地址上（9100 端口），谁来访问就给谁看。
- **Prometheus（记账员）**：每隔 15 秒，挨个去 3 台机器的探头那里把数据抄回来，存进自己的数据库。它负责「采集 + 存历史」。
- **Grafana（画图员）**：把 Prometheus 存的数据画成曲线图，一个页面就能看清 3 台机器的 CPU、内存、磁盘走势。

打个比方：探头是每台机器上的体温计，Prometheus 是每 15 秒来抄一次体温的护士，Grafana 是把抄下来的数字画成体温曲线的图表。只看一次体温没用，曲线才能看出「在发烧还是在退烧」。

为什么运维都要学它：现在公司监控服务器、容器、接口，Prometheus + Grafana 是最主流的组合之一。面试问监控，基本绕不开它。它和我们之前做的 Zabbix 区别是：Zabbix 强在「出事了报警通知你」，Prometheus + Grafana 强在「把指标画成图看趋势」。两个都做过，面试就能对比着讲。

## 我们要做成什么样

3 台机器（CentOS 7.9）：原机 192.168.9.100、web01 是 192.168.9.101、web02 是 192.168.9.102。

做完之后是这样：

| 机器 | 装什么 | 端口 |
|---|---|---|
| .100（原机） | Prometheus 2.54.1 + Grafana 11.2.0 + Node Exporter 1.8.2 | 9090、3000、9100 |
| .101（web01） | 只装 Node Exporter 1.8.2 | 9100 |
| .102（web02） | 只装 Node Exporter 1.8.2 | 9100 |

最后能在浏览器打开仪表盘，看到 CPU、内存、磁盘、在线目标数 4 个面板，数据在动。实操时建好的仪表盘地址是 http://192.168.9.100:3000/d/node3 。注意：如果你是照本文在浏览器里手动新建仪表盘，Grafana 会自动生成一串随机字符当网址编号（UID），地址栏里不一定是 `node3`，这是正常的，以你自己保存后地址栏显示的实际地址为准，不要为了凑 `node3` 去改东西。

本文是**纯手动操作版**：假设你自己坐在电脑前，FinalShell 里开着 3 台机器的标签页，一台一台手动敲、手动用 vim 改文件。每个要改的文件都写清了「用什么打开、原来长什么样、删哪行加哪行、怎么保存、改完敲什么命令生效、在哪看结果」。文末附录有一键脚本版对照，只作对照，主线请按手动版走，这样面试时你能说清每一步在干什么。

## 准备工作

### 准备 1【自己电脑上】FinalShell 开好 3 个标签页，先分清哪台是哪台

1. 在 FinalShell 里分别连接 192.168.9.100、192.168.9.101、192.168.9.102，都用 root 登录，这样顶部就有 3 个标签页。
2. 后面每一步标题都标了机器，如【.100】就是先点 .100 那个标签页再敲命令。**敲命令前先看一眼当前标签页是不是对的机器**，这是手动操作最容易犯的错：在错的机器上装了东西，自己还不知道。
3. 不确定当前标签页是哪台时，在这个标签页里敲下面这条，看输出里有没有对应的 192.168.9.10x 地址：

```bash
ip addr | grep 192.168.9
```

`ip addr` 是看本机网卡和 IP；`|` 是把前面的输出交给后面的命令；`grep 192.168.9` 是只挑出包含这串数字的行。输出里出现 `192.168.9.101`，说明当前标签页就是 .101。

### 准备 2【.100】3 个安装包先弄到 .100 的 /root/pkg 目录

安装包 3 个：`prometheus-2.54.1.linux-amd64.tar.gz`、`grafana-11.2.0.linux-amd64.tar.gz`、`node_exporter-1.8.2.linux-amd64.tar.gz`。

**包怎么进虚拟机（重要）**：我们实操时虚拟机里直接下载失败了——镜像站返回 403、GitHub 连不上。所以包是在外面下好、切成每片 40M（因为单文件有 50M 上限）、传到自己电脑，再拖进 FinalShell 上传到 .100 的 /root 目录，最后在 .100 上把分片拼回整包。

手动做的时候按这个顺序：

1. 点 FinalShell 的 **.100 标签页**，先建一个专门放包的目录并进去：

```bash
mkdir -p /root/pkg
cd /root/pkg
```

`mkdir -p` 是建目录，`-p` 表示目录已经存在也不报错；`cd` 是进入这个目录。后面所有解压都在 /root/pkg 里做，文件不会散得到处都是。

2. 把电脑上的分片文件拖进 FinalShell，上传到 .100 的 /root/pkg（拖拽时看清上传路径是 /root/pkg）。传完在 .100 上敲 `ls -lh` 看一眼，分片都在、大小对得上（比如每片 40M、最后一片小一点）再往下走。`ls -lh` 是列出当前目录文件，`-lh` 是用 M、G 这种人看得懂的单位显示大小。

3. 把分片按顺序拼回整包。以 Grafana 为例，实操时的拼包命令长这样（后面问题部分有图）：

```bash
cat graf.part.aa graf.part.ab graf.part.ac graf.part.ad > grafana-11.2.0.linux-amd64.tar.gz
```

这条命令拆开看：`cat` 是把几个文件内容连起来输出；`>` 是把输出写进右边的文件。所以整句就是「把 aa、ab、ac、ad 四片按顺序拼成 grafana-11.2.0.linux-amd64.tar.gz」。顺序千万不能错，错了包就坏了。其他两个包如果也是分片传进来的，同理各拼一次，文件名换成各自的。拼完用 `ls -lh` 看 3 个整包的大小，和原包一致就对了；如果某个包本来就是整包拖进来的，不用拼。

4. 最后在 .100 上敲 `ls -lh /root/pkg` 确认：3 个 `.tar.gz` 整包都在。后面步骤里写的包名就按上面这 3 个全名；如果你手里的包名和这里不一样（比如被改名成了 `node_exporter.tar.gz`），就把后面命令里的包名换成你 `ls` 看到的实际名字，**前后要一致，不要混着用**。

.101 和 .102 不需要从电脑再传包：它们要用的 Node Exporter 包，在第 1 步里从 .100 上下载，方法写在第 1 步开头。

## 一步步做

> **先学会用 vim 改文件（下面每个文件都按这个套路）**
>
> 本文所有文件都用 vim 手动改，不用一键写文件命令。先把这几个动作记住，后面就不用每次重新学：
>
> | 动作 | 怎么按 | 说明 |
> |---|---|---|
> | 打开文件 | 敲 `vim 文件完整路径` 回车，如 `vim /etc/systemd/system/node_exporter.service` | 文件不存在时 vim 会打开一个空文件，底部可能显示 `[New File]`，这正常，保存后文件就建好了 |
> | 进入编辑 | 按 `i` | 左下角出现 `-- INSERT --`，这时才能打字、删字 |
> | 移动光标 | 方向键上下左右 | 编辑状态和非编辑状态都能用方向键 |
> | 退出编辑 | 按 `Esc` | 左下角的 `-- INSERT --` 消失，回到命令状态 |
> | 保存并退出 | 非编辑状态下敲 `:wq` 回车 | w 是保存（write），q 是退出（quit） |
> | 不保存退出 | 非编辑状态下敲 `:q!` 回车 | 改乱了想放弃重来就用这个，文件保持原样 |
> | 删掉一整行 | 非编辑状态下把光标移到那一行，按 `dd`（连按两下 d） | 删错了按 `u` 可以撤销一步 |
> | 查找关键词 | 非编辑状态下敲 `/关键词` 回车，如 `/scrape_configs` | 光标会跳到找到的那一行；找不到时底部会报 `E486: Pattern not found`，说明文件里没有这个词 |
> | 到文件末尾 | 非编辑状态下按 `G`（大写，Shift+g） | 光标跳到最后一行 |
> | 到文件开头 | 非编辑状态下连按 `gg` | 光标跳到第一行 |
> | 在下一行新起一行编辑 | 非编辑状态下按 `o`（小写） | 光标所在行下面多出一行空行，并自动进入编辑状态（左下角出现 `-- INSERT --`） |
> | 在上一行新起一行编辑 | 非编辑状态下按 `O`（大写，Shift+o） | 光标所在行上面多出一行空行，并进入编辑状态 |
>
> 两个容易踩的点：
>
> - **粘贴多行内容前先开粘贴模式**：非编辑状态下敲 `:set paste` 回车，再按 `i` 粘贴（用 FinalShell 的粘贴功能），粘完按 `Esc`，再敲 `:set nopaste` 回车关掉。不开这个，vim 会自作主张给每行加缩进，粘出来的内容像楼梯一样越缩越深，配置文件就错了。粘完务必逐行看一遍缩进对不对。
> - **改已有文件前先看清原内容**：打开后如果文件不是空的、里面有旧内容，不要直接往下追加（会变成两份重复配置）。要么按步骤里说的改那几行，要么在非编辑状态下连按 `gg` 回到开头、再敲 `dG` 把全文删空，然后按 `i` 从头写。`dG` 是「从当前行删到文件末尾」，用之前确认这个文件确实可以全删（本文的服务文件可以，prometheus.yml 不要全删，按第 2 步的方法改）。

### 第 1 步【.100、.101、.102 三台分别做】装 Node Exporter（探头）

干什么：探头装上后，每台机器的 9100 端口就能看到 CPU、内存等原始数据，等 Prometheus 来抓。**3 台机器敲的命令一模一样，但必须一台一台各做一遍**，只在 .100 上装是不够的，.101 和 .102 不装探头，Prometheus 就抓不到它俩的数据。

#### 1.1 先把 Node Exporter 包分发到 .101 和 .102

包现在只在 .100 的 /root/pkg 里。让 .100 临时开一个下载服务，.101 和 .102 自己来下载：

**① 点 .100 标签页**，敲：

```bash
cd /root/pkg
ls -lh node_exporter-1.8.2.linux-amd64.tar.gz
python -m SimpleHTTPServer 18080 &
```

- 第一行进放包的目录；第二行确认包确实在这里（能列出文件和大小才继续，报 `No such file` 就是包名不对或不在这个目录，先 `ls -lh` 看实际文件名）。
- 第三行启动一个最简单的网页下载服务，端口 18080，当前目录就是 /root/pkg，所以 /root/pkg 里的文件都能被下载。最后的 `&` 表示放后台运行，敲完终端会立刻回到可输入状态（可能打印一行 `[1] 12345` 这样的后台任务号），不占住终端。注意：这个临时服务开着期间，谁都能下载这个目录里的文件，所以用完必须关（见下面 ③）。

**② 点 .101 标签页**，敲：

```bash
mkdir -p /root/pkg
cd /root/pkg
wget http://192.168.9.100:18080/node_exporter-1.8.2.linux-amd64.tar.gz
ls -lh
```

`wget` 就是「从网址下载文件」，下载到当前目录。正常看到下载进度跑到 100%，最后 `ls -lh` 能看到这个包，大小和 .100 上的一致。

**③ 点 .102 标签页**，把 ② 的四条命令原样再敲一遍（在 .102 上建目录、进目录、下载、看大小）。

**④ 回到 .100 标签页**，关掉临时下载服务：

```bash
jobs
kill %1
jobs
```

`jobs` 是看当前终端有哪些后台任务；`kill %1` 是把 1 号后台任务关掉（`%1` 指刚才那个下载服务）。如果 `jobs` 显示的编号不是 1，就把 `%1` 换成实际编号。最后再敲一次 `jobs`，没有输出了，说明临时服务已经关掉。**这一步不要忘**，不然等于在 .100 上一直开着一个谁都能下载的口子。

#### 1.2 在一台机器上装探头（下面的 A~D 在 .100 做完，再去 .101、.102 各重做一遍）

**A. 解压，把程序文件放到系统能找到的位置**

先点 **.100 标签页**，敲：

```bash
cd /root/pkg
tar xf node_exporter-1.8.2.linux-amd64.tar.gz
ls
cp node_exporter-1.8.2.linux-amd64/node_exporter /usr/local/bin/
```

- `tar xf`：解压 tar.gz 包。x 是解压，f 是后面跟文件名。解压后当前目录多出一个 `node_exporter-1.8.2.linux-amd64` 文件夹，`ls` 能看到它。
- `cp`：复制。把解压出来的 node_exporter 程序复制到 /usr/local/bin/，这是系统放自己装的程序的常用目录。如果敲完提示 `overwrite?`（问要不要覆盖已有的同名文件），敲 `y` 回车。

**B. 用 vim 写服务文件，让探头开机自动启动、挂了自动重启**

在当前这台机器上敲：

```bash
vim /etc/systemd/system/node_exporter.service
```

打开后**文件原来是空的**（底部可能显示 `[New File]`），因为这是我们新建的服务文件。如果打开后里面已经有内容，说明这台机器以前写过这个文件：先按 `Esc` 再敲 `:q!` 回车退出别乱改，对照下面要写的内容看旧内容对不对；不对就重新打开、连按 `gg` 回开头、敲 `dG` 删空，再按下面写。

文件是空的时：按 `i` 进入编辑（左下角出现 `-- INSERT --`），把下面 9 行逐行敲进去（或先 `:set paste` 再粘贴，方法见开头小框）。注意每行顶格写、不要加空格缩进：

```ini
[Unit]
Description=Node Exporter
After=network.target
[Service]
ExecStart=/usr/local/bin/node_exporter
Restart=on-failure
[Install]
WantedBy=multi-user.target
```

这几行不用背，知道三行关键的就行：`ExecStart` 是启动时运行哪个程序；`Restart=on-failure` 是程序挂了自动重启；`WantedBy=multi-user.target` 是开机正常启动时跟着启动。`[Unit]`、`[Service]`、`[Install]` 是三个段落的标题，照抄不要改。

写完按 `Esc` 退出编辑，再敲 `:wq` 回车保存退出。

**C. 让系统认这个新服务并启动它（还在当前这台机器上敲）**

```bash
systemctl daemon-reload
systemctl enable node_exporter
systemctl start node_exporter
systemctl status node_exporter
```

- `daemon-reload`：告诉系统「我新写了服务文件，重新读一遍」，不敲这句系统不认识新服务。
- `enable`：设开机自启。正常会打印一行类似 `Created symlink ...` 的提示。
- `start`：现在立刻启动。没输出就是好消息。
- `status`：看服务状态。正常看到绿色的 `active (running)`，说明探头在运行。看完按 `q` 退出状态页面，回到命令行。如果看到红色的 `failed`，先别往下走，记下报错行，多半是 B 步服务文件写错了（比如 ExecStart 路径拼错），重新 `vim` 打开对照修正，保存后依次敲 `systemctl daemon-reload` 和 `systemctl restart node_exporter` 再看 status。

**D. 验证这台机器的探头活着（还在当前这台机器上敲）**

```bash
curl http://127.0.0.1:9100/metrics | head
```

`curl` 是在命令行访问网页；`127.0.0.1` 是本机自己；`| head` 是只看前几行。看到一堆 `node_cpu_...`、`node_memory_...` 开头的行，就是探头在正常报数据。如果报 `Connection refused`（连接被拒绝），说明探头没起来，回 C 步看 status。

**E. 换下一台，把 A~D 原样重做**

.100 做完 A~D 并验证通过后：

1. 点 **.101 标签页**，把 A、B、C、D 四步的命令在 .101 上原样再做一遍（.101 的包已经在 1.1 里下载到 /root/pkg 了，所以 A 步的解压能直接做）。B 步的服务文件内容和 .100 上一字不差，照样用 vim 新建写入。
2. .101 验证通过后，点 **.102 标签页**，再把 A、B、C、D 在 .102 上原样做一遍。

三台都做完、每台 D 步都能看到 node_ 开头的数据行，第 1 步才算完成。心里默念一句检查：**.100 装了、.101 装了、.102 装了**，不要漏台。

### 第 2 步【只在 .100 做】装 Prometheus（记账员）

干什么：Prometheus 只装在 .100 一台上，它负责每 15 秒去 3 台机器的探头（9100 端口）抄数据回来存好。**这一步不要去 .101、.102 上敲。**

#### 2.1 解压，把整个目录挪到 /usr/local/ 下统一管理

点 **.100 标签页**，敲：

```bash
cd /root/pkg
tar xf prometheus-2.54.1.linux-amd64.tar.gz
ls -d prometheus-2.54.1.linux-amd64
mv prometheus-2.54.1.linux-amd64 /usr/local/prometheus
ls /usr/local/prometheus
```

- `tar xf` 解压，解出 `prometheus-2.54.1.linux-amd64` 文件夹；`ls -d 文件夹名` 是确认这个文件夹确实解出来了。
- `mv` 是移动/改名，这里是把解压出的目录改名成 prometheus 放到 /usr/local/。
- 最后一行列出 /usr/local/prometheus 里的文件，正常能看到 `prometheus`（主程序）、`prometheus.yml`（配置文件）、`promtool`（配置检查工具）这几个名字。如果 `mv` 之前 /usr/local/prometheus 就已经存在（以前装过），`mv` 会把新目录塞进旧目录里变成 /usr/local/prometheus/prometheus-2.54.1.linux-amd64，那就乱了：先敲 `ls /usr/local/prometheus` 看清现状，确认是旧的残留再处理，不要闭着眼继续。

#### 2.2 用 vim 改配置文件，告诉它去哪 3 台抓数据

在 .100 上敲：

```bash
vim /usr/local/prometheus/prometheus.yml
```

**文件原来长什么样**：这是 Prometheus 自带的默认配置，不是空文件。里面有好几段（global、alerting、rule_files、scrape_configs），我们只动最后一段 `scrape_configs`。它默认的样子大致是这样（引号可能是单引号也可能是双引号，不用纠结）：

```yaml
scrape_configs:
  - job_name: 'prometheus'
    static_configs:
      - targets: ['localhost:9090']
```

意思是：默认只抓 Prometheus 自己（localhost:9090），也就是它自己监控自己。我们要让它去抓 3 台机器的探头。有两种改法，**选一种做就行，不要两种都做**：

- **改法一（推荐）：保留默认那组，在 scrape_configs 下面再新增一组 node 任务。** 好处是 Prometheus 自己监控自己的那组还在，以后想看 Prometheus 本身的指标也有数据；targets 页面上会多一个 prometheus 目标，这是正常的（2.4 里会说怎么看）。
- **改法二：把默认那组直接改成 node 任务。** targets 页面上就只有 3 个目标，干净，但 Prometheus 自身指标没人抓了。练习阶段用这种也完全没问题。

先顺手确认抓取间隔：打开文件后在非编辑状态敲 `/scrape_interval` 回车，光标会跳到 `scrape_interval: 15s` 这一行。已经是 `15s`（每 15 秒抓一次）就不用改；如果不是，把光标移到数字处按 `i` 改成 `15s` 再按 `Esc`。

**改法一（推荐，新增 node 任务）具体操作：**

1. 按 `Esc` 确保在非编辑状态（左下角没有 `-- INSERT --`）。
2. 按 `G`（大写）跳到文件最后一行。默认配置里最后一行就是 `      - targets: ['localhost:9090']` 那一行（如果文件末尾有空行，光标落在空行上也没关系）。
3. 按 `o`（小写），在下面新起一行并自动进入编辑状态（左下角出现 `-- INSERT --`）。
4. 逐行敲入下面 3 行。**缩进用空格、不要用 Tab，空格数必须和写的一样**：第一行行首 2 个空格，第二行行首 4 个空格，第三行行首 6 个空格。敲的时候注意：按回车换行后 vim 可能自动带上上一行的缩进，如果行首空格多了，用退格键删到对的数目再敲内容；如果用粘贴，先按开头小框的方法 `:set paste` 再粘，粘完逐行核对空格数。

```yaml
  - job_name: 'node'
    static_configs:
      - targets: ['192.168.9.100:9100', '192.168.9.101:9100', '192.168.9.102:9100']
```

5. 敲完按 `Esc`，再敲 `:wq` 回车保存退出。

改完后 scrape_configs 这一段应该是这个样子（默认组在上、新增组在下，两组缩进对齐）：

```yaml
scrape_configs:
  - job_name: 'prometheus'
    static_configs:
      - targets: ['localhost:9090']
  - job_name: 'node'
    static_configs:
      - targets: ['192.168.9.100:9100', '192.168.9.101:9100', '192.168.9.102:9100']
```

**改法二（把默认组改掉）具体操作：**

1. 按 `Esc` 确保在非编辑状态，敲 `/job_name` 回车，光标跳到 `  - job_name: 'prometheus'` 这一行。
2. 按 `dd` 把这一行删掉；再按 `O`（大写）在上一行位置新起一行进入编辑，敲入下面这一行（行首 2 个空格），敲完按 `Esc`：

```yaml
  - job_name: 'node'
```

3. 用方向键把光标移到 `      - targets: ['localhost:9090']` 这一行，按 `dd` 删掉；再按 `o`（小写）在下面新起一行进入编辑，敲入下面这一行（行首 6 个空格），敲完按 `Esc`：

```yaml
      - targets: ['192.168.9.100:9100', '192.168.9.101:9100', '192.168.9.102:9100']
```

4. 中间那行 `    static_configs:`（行首 4 个空格）不要动。最后敲 `:wq` 回车保存退出。

改完后 scrape_configs 这一段应该是：

```yaml
scrape_configs:
  - job_name: 'node'
    static_configs:
      - targets: ['192.168.9.100:9100', '192.168.9.101:9100', '192.168.9.102:9100']
```

两种改法里这几行是什么意思：

- `job_name: 'node'`：给这组抓取任务起个名字叫 node，以后查数据时能按这个名字筛选（第 5 步的查询语句里就用到了）。
- `targets`：要抓的目标清单，就是 3 台机器的 IP 加探头端口 9100。
- YAML 文件靠缩进表示层级，所以空格数错一位，Prometheus 就启动不了。这也是为什么上面把每行几个空格都写死了。

**保存后先检查语法，再启动**（还在 .100 上敲）：

```bash
/usr/local/prometheus/promtool check config /usr/local/prometheus/prometheus.yml
```

`promtool` 是 Prometheus 自带的检查工具，`check config` 是检查配置文件语法。正常看到一行 `SUCCESS: ... is valid prometheus config file syntax`（SUCCESS 就是成功）。如果报 error 并指出第几行，多半是那行缩进空格数不对或用了 Tab，重新 `vim` 打开跳到那行改，保存后再敲一遍检查，直到 SUCCESS 为止。

#### 2.3 用 vim 写 Prometheus 服务文件并启动

还在 .100 上敲：

```bash
vim /etc/systemd/system/prometheus.service
```

打开后**文件原来是空的**（新建文件）。按 `i` 进入编辑，把下面 9 行逐行敲进去（顶格写、不加缩进；`ExecStart` 那行很长，**必须是一整行，不要中途按回车换行**，终端里显示时自动折行没关系）：

```ini
[Unit]
Description=Prometheus
After=network.target
[Service]
ExecStart=/usr/local/prometheus/prometheus --config.file=/usr/local/prometheus/prometheus.yml --storage.tsdb.path=/usr/local/prometheus/data
Restart=on-failure
[Install]
WantedBy=multi-user.target
```

ExecStart 那行两个参数：`--config.file` 指定配置文件在哪（就是 2.2 改的那个）；`--storage.tsdb.path` 指定抓回来的数据存哪个目录（/usr/local/prometheus/data，目录不存在时 Prometheus 会自己建）。

写完按 `Esc`，敲 `:wq` 回车保存退出。然后在 .100 上敲：

```bash
systemctl daemon-reload
systemctl enable prometheus
systemctl start prometheus
systemctl status prometheus
```

四条的含义和第 1 步一样：重新读服务文件、设开机自启、立刻启动、看状态。正常 status 里是绿色的 `active (running)`，按 `q` 退出。如果是 `failed`，敲 `journalctl -u prometheus -n 50 --no-pager` 看最近 50 行日志找报错（`journalctl` 是看系统服务日志的命令，`-u prometheus` 是只看这个服务），常见原因是 prometheus.yml 缩进错了——回 2.2 用 promtool 检查那一步排查，改好后敲 `systemctl restart prometheus` 再看 status。

#### 2.4 在浏览器看抓取结果

在自己电脑的浏览器打开 http://192.168.9.100:9090/targets ，这是 Prometheus 的目标状态页：

- 用**改法一**的：页面上应该有 4 个目标——`prometheus` 组 1 个（localhost:9090）加 `node` 组 3 个（.100/.101/.102 的 9100），状态全是绿色的 **UP**。
- 用**改法二**的：页面上 3 个目标（node 组的 3 台），全是绿色 UP。

UP 就是「抓到了」，DOWN 就是没抓到。如果某台是 DOWN，先别改配置，去问题 4 按步骤查（多半是那台探头没起来）。

### 第 3 步【只在 .100 做】装 Grafana（画图员）

干什么：Grafana 也只装在 .100 上，它从本机的 Prometheus 读数据画图。**这一步同样不要去 .101、.102 上敲。**

#### 3.1 解压，挪到 /usr/local/ 下

点 **.100 标签页**，敲：

```bash
cd /root/pkg
tar xf grafana-11.2.0.linux-amd64.tar.gz
ls -d grafana-v11.2.0
mv grafana-v11.2.0 /usr/local/grafana
ls /usr/local/grafana
```

注意 Grafana 解压出来的文件夹名带一个 `v`：`grafana-v11.2.0`，和包名不完全一样，`mv` 时别敲错。最后一行列出 /usr/local/grafana 的内容，正常能看到 `bin`、`conf` 等文件夹。

#### 3.2 先用 vim 写 Grafana 配置文件 custom.ini（关掉匿名免登录）

在启动 Grafana 之前，先把它的配置文件写好。在 .100 上敲：

```bash
vim /usr/local/grafana/conf/custom.ini
```

**文件原来是什么样**：这个文件很可能是**新建的空文件**（底部显示 `[New File]` 或打开后一片空白），因为 Grafana 安装包里不一定自带 custom.ini，它是留给我们自己写的。分两种情况处理：

- **打开是空的**：按 `i` 进入编辑，把下面 2 行敲进去（顶格写），敲完按 `Esc`，敲 `:wq` 回车保存：

```ini
[auth.anonymous]
enabled = false
```

- **打开已经有内容**：先在非编辑状态敲 `/auth.anonymous` 回车查找。如果光标跳到 `[auth.anonymous]` 这一行，说明已经有这一段了：用方向键移到它下面 `enabled = ...` 那一行，看等号后面是不是 `false`；如果是 `true`，把光标移到 `true` 处按 `i` 进入编辑、删掉 `true` 改敲 `false`，按 `Esc` 后 `:wq` 保存；已经是 `false` 就直接 `:q!` 退出不用改。如果底部报 `E486: Pattern not found`，说明文件里还没有这一段：按 `G` 跳到文件末尾，按 `o` 新起一行，把上面 2 行敲进去（第一行 `[auth.anonymous]`、第二行 `enabled = false`），按 `Esc` 后 `:wq` 保存。**不要在已有 `[auth.anonymous]` 段的情况下再追加一份**，重复段落会让配置出问题。

这两行的意思：`[auth.anonymous]` 是「匿名访问」这一段配置，`enabled = false` 就是匿名访问关着，进页面必须输账号密码。**明确要求：不要开匿名免登录。** 免登录就是不用账号密码谁都能看，练习图省事开过，结果惹出一堆登录问题（见问题 2）。

#### 3.3 用 vim 写 Grafana 服务文件并启动

还在 .100 上敲：

```bash
vim /etc/systemd/system/grafana.service
```

打开后**文件原来是空的**（新建文件）。按 `i` 进入编辑，把下面 9 行逐行敲进去（顶格写；`ExecStart` 那行同样必须是一整行，不要中途回车）：

```ini
[Unit]
Description=Grafana
After=network.target
[Service]
ExecStart=/usr/local/grafana/bin/grafana server --homepath=/usr/local/grafana --config=/usr/local/grafana/conf/custom.ini
Restart=on-failure
[Install]
WantedBy=multi-user.target
```

`--homepath` 是 Grafana 的家目录；`--config` 是它的配置文件 custom.ini，就是 3.2 刚写好的那个——启动命令里指向它，3.2 的设置才会生效。

写完按 `Esc`，敲 `:wq` 回车保存退出。然后在 .100 上敲：

```bash
systemctl daemon-reload
systemctl enable grafana
systemctl start grafana
systemctl status grafana
```

正常 status 里是绿色的 `active (running)`，按 `q` 退出。如果是 `failed`，敲 `journalctl -u grafana -n 50 --no-pager` 看日志找报错。

#### 3.4 在浏览器看 Grafana 起没起

在自己电脑的浏览器打开 http://192.168.9.100:3000 ，出现 Grafana 登录页（有用户名、密码输入框），说明 Grafana 已经在 .100 上跑起来了。如果打不开，先回 .100 敲 `systemctl status grafana` 确认服务是 running，再检查浏览器里 IP 和端口有没有敲错。

### 第 4 步【浏览器 + .100】设 Grafana 密码，确认免登录是关的

1. 在浏览器 http://192.168.9.100:3000 登录页，用户名填 `admin`、密码填 `admin`（第一次登录的默认账号密码都是 admin），点 Log in 登录。
2. 第一次登录后系统会要求改密码：在新密码框填 `<your-password>`，确认密码框再填一遍 `<your-password>`，点 Submit 提交。我们实操时改成的就是 <your-password>（练习口令）。如果没有弹出改密码、直接进了首页，说明这个 Grafana 以前已经改过密码了，用 admin / <your-password> 能登进去就行；登不进去看问题 2 和问题 3。
3. 回到 FinalShell 点 **.100 标签页**，再打开配置文件确认一遍匿名是关的：

```bash
vim /usr/local/grafana/conf/custom.ini
```

确认里面有 `[auth.anonymous]` 段、下面一行是 `enabled = false`。没问题就按 `Esc` 后敲 `:q!` 退出（不改动）。如果发现是 `true`，按 3.2 的方法改成 `false` 并 `:wq` 保存，然后在 .100 上敲 `systemctl restart grafana` 让改动生效，等几秒再刷新浏览器。

4. 验证免登录确实关了：退出 Grafana 登录（点左下角头像或菜单里的 Sign out），或者开一个浏览器无痕窗口，直接打开 http://192.168.9.100:3000 ，应该被要求登录、看不到仪表盘内容。如果不登录就能直接看到图，说明匿名还开着，回第 3 小步检查 custom.ini 并重启 Grafana；还不行看问题 2（多半是浏览器里留着旧的匿名会话，要清 Cookie）。

### 第 5 步【浏览器手动点】Grafana 连上 Prometheus，建仪表盘

这步全在自己电脑的浏览器里点，不敲命令。先登录 http://192.168.9.100:3000 （admin / <your-password>）。

#### 5.1 建数据源：告诉 Grafana 去哪读数据

1. 点左侧菜单的 **Connections**（连接），再点它下面的 **Data sources**（数据源）。
2. 点页面右上角的 **Add data source**（添加数据源）按钮。
3. 在列表里找到 **Prometheus**，点它。
4. 打开设置页后，Name（名称）保持默认的 Prometheus 不用改；找到 **Connection** 区域的 **URL** 输入框，填：

```text
http://127.0.0.1:9090
```

为什么填 127.0.0.1 不填 192.168.9.100？因为 Grafana 和 Prometheus 装在同一台 .100 上，对 Grafana 来说 Prometheus 就在「自己这台机器」上，所以填本机地址 127.0.0.1 加 Prometheus 的端口 9090。其他选项都不用动。

5. 拉到页面最底部，点 **Save & test**（保存并测试）按钮。正常会弹出绿色提示，大意是成功查询到了 Prometheus（Successfully queried the Prometheus API 之类），说明连通了。如果是红色报错，先检查 URL 有没有敲错，再回 .100 确认 Prometheus 服务是 running（`systemctl status prometheus`）。

#### 5.2 新建仪表盘

1. 点左侧菜单的 **Dashboards**（仪表盘）。
2. 点右上角的 **New**（新建）按钮，在下拉里点 **New dashboard**（新建仪表盘）。打开一个空仪表盘，页面中间有 **Add visualization**（添加可视化）按钮。
3. 先不要急着保存，按 5.3 把 4 个面板一个一个加完，最后一起保存（5.4）。

#### 5.3 加 4 个面板（每个面板的操作套路相同，只是查询语句、标题、图表类型不同）

**每个面板都按这个套路点一遍：**

1. 第一个面板点页面中间的 **Add visualization**；后面再加面板时，点仪表盘顶部工具栏的 **Add** 按钮，在下拉里点 **Visualization**。
2. 如果弹出选择数据源的列表，点 **Prometheus**（就是 5.1 建的那个）。然后进入面板编辑页：上面是图表预览，下面是查询编辑区，右边是面板设置。
3. 在查询编辑区找到 **Builder / Code** 切换（在查询框上方），点 **Code**。这样就能直接敲查询语句（PromQL，Prometheus 的查询语言），不用在 Builder 里一格一格选。
4. 把下面对应面板的查询语句**照抄**进查询框（一字不差，包括括号和引号；这些语句是照抄示例，现阶段不用背，知道它大概查的是什么就行，每条下面有一句人话解释）。
5. 点查询框右上方的 **Run queries**（运行查询）按钮，看上方预览区有没有出现曲线或数字。刚装完数据还少，CPU 那个面板要等几分钟才有像样的曲线，预览区有一条线在动就是对的；如果显示 No data，先检查查询语句有没有抄错，再看问题 5。
6. 在右边设置区的 **Panel options**（面板选项）里找到 **Title**（标题）输入框，把默认标题改成下面对应面板的标题。
7. 在右边设置区顶部选图表类型：CPU、内存、磁盘选 **Time series**（时间序列，就是折线图）；在线目标数选 **Stat**（大数字）。CPU、内存、磁盘这 3 个面板再多做一步：在右边设置区往下找 **Standard options**（标准选项）里的 **Unit**（单位），点开搜索 `percent`，选 **Percent (0-100)**，这样纵轴和数值会带 % 号（因为查询语句算出来的已经是 0~100 的百分数）。
8. 点右上角的 **Apply**（应用）按钮，面板就落到仪表盘上了，回到仪表盘页面。接着按套路加下一个面板。

**面板 1：CPU 使用率**

- 查询语句（照抄）：

```text
100 * (1 - avg by (instance) (rate(node_cpu_seconds_total{job="node", mode="idle"}[5m])))
```

人话：先算每台机器 CPU 空闲（idle）的时间占比，用 1 减掉就是忙碌占比，再乘 100 变成百分数。`instance` 是机器标识，所以图里每台机器一条线。

- 标题改成：`CPU使用率`
- 图表类型：Time series，单位 Percent (0-100)。

**面板 2：内存使用率**

- 查询语句（照抄）：

```text
100 * (1 - (node_memory_MemAvailable_bytes{job="node"} / node_memory_MemTotal_bytes{job="node"}))
```

人话：可用内存除以总内存是空闲占比，1 减掉它再乘 100，就是内存使用率百分数。

- 标题改成：`内存使用率`
- 图表类型：Time series，单位 Percent (0-100)。

**面板 3：磁盘根分区使用率**

- 查询语句（照抄）：

```text
100 * (1 - (node_filesystem_avail_bytes{job="node", mountpoint="/"} / node_filesystem_size_bytes{job="node", mountpoint="/"}))
```

人话：根分区（mountpoint="/"）的可用空间除以总空间是空闲占比，1 减掉再乘 100，就是根分区使用率百分数。

- 标题改成：`磁盘根分区使用率`
- 图表类型：Time series，单位 Percent (0-100)。

**面板 4：在线目标数**

- 查询语句（照抄）：

```text
sum(up{job="node"})
```

人话：`up` 是 Prometheus 自带的指标，目标在线是 1、抓不到是 0；`sum` 把 node 组 3 台的 up 加起来，3 台全在线时结果就是 3，掉一台就变成 2。

- 标题改成：`在线目标数`
- 图表类型：Stat（大数字），单位不用改。

#### 5.4 保存仪表盘

1. 4 个面板都加完后，点仪表盘右上角的 **Save dashboard**（保存仪表盘，软盘图标）按钮。
2. 弹出的保存框里，Title（标题）填 `Node Monitor 3`，Folder（文件夹）保持默认的 General，点 **Save** 保存。
3. 保存后看一眼浏览器地址栏，把这个仪表盘的实际地址记下来（形如 http://192.168.9.100:3000/d/一串随机字符/node-monitor-3 ）。实操时建好的仪表盘地址是 http://192.168.9.100:3000/d/node3 ，你手动新建的随机字符和它不一样是正常的，以你地址栏的实际地址为准。
4. 顺手把仪表盘右上角的时间范围选成 **Last 1 hour**（最近 1 小时），刷新间隔选 **30s**，这样页面会自己刷新、曲线往前走，看着数据是活的。

如果保存时提示标题已存在（说明以前建过同名的 Node Monitor 3），要么去 Dashboards 列表里打开已有的那个用，要么把标题改成 `Node Monitor 3-手动版` 再保存，不要纠结。

正常看到什么：打开保存好的仪表盘，4 个面板都有曲线或数字，在线目标数显示 3，等 30 秒页面自动刷新，曲线在往前走。

## 怎么验证做成功了

按这个顺序一个个确认，哪个不对就停在哪个查：

1. **探头活着**：在 FinalShell 里分别点 .100、.101、.102 标签页，每台敲 `curl http://127.0.0.1:9100/metrics | head`，都看到 node_ 开头的数据行。哪台看不到，就回第 1 步查哪台。
2. **Prometheus 抓到了**：浏览器打开 http://192.168.9.100:9090/targets ，看 node 组的 3 个目标是不是全是绿色 UP（用改法一的还会多一个 prometheus 组的目标，也应该是 UP）。再点页面上方的 Graph（查询），在查询框输入 `up{job="node"}` 点执行，看到 3 条结果、每条值是 1。`up` 是 Prometheus 自带的指标，1 表示目标在线，0 表示抓不到。3 条全是 1 = 3 台全在线。
3. **Grafana 能登录**：打开 http://192.168.9.100:3000 ，用 admin / <your-password> 能登进去。
4. **免登录确实关了**：退出登录（或开浏览器无痕窗口）直接打开仪表盘地址（实操地址 http://192.168.9.100:3000/d/node3 ，或你手动建的实际地址），应该被要求登录，而不是直接看到图。
5. **仪表盘有数据**：登录后打开仪表盘，4 个面板都有曲线/数字，在线目标数是 3，等 15 秒以上刷新，曲线在往前走。

## 遇到的问题和怎么解决的

### 问题 1：安装包在虚拟机里下不下来（镜像 403 / 连不上）

现象：试了好几个镜像源下载 Prometheus 和 Grafana，不是失败就是只下到一个 13K 的小文件（那是错误页面，不是真包）。下图就是当时终端：几个 TRY 的地址后面全是 fail。

![多个镜像源下载失败](images/mirror-sources-failed.jpg)

原因：CentOS 7 太老，很多源已经失效；虚拟机网络访问 GitHub、Grafana 官网也不通。这在老系统上很常见，不是你命令敲错了。

解决：换思路，包不在虚拟机里下。在外面把包下好，切成每片 40M（单文件上传有 50M 上限），传到自己电脑，再拖进 FinalShell 上传到 .100，最后用 `cat 分片... > 整包` 拼回去。下图下方文件列表里能看到 graf.part.ac（40 MB）、graf.part.ad（3 MB）这些分片，终端里就是拼包命令。

![分片包和拼包命令](images/download-failed-split-packages.jpg)

记住这个套路：老系统 + 下不动包 = 外面下好分片传进来拼。项目做完后，电脑上的分片文件移回收站删掉，别占地方。

### 问题 2：Grafana 登录老是报「用户名或密码无效」，密码明明没错

现象：<your-password> 输进去就是登不上，反复报密码错。

原因：两个坑叠在一起。第一，之前开过匿名免登录，浏览器里留着一个「匿名会话」，你再点登录，浏览器还拿着旧会话，冲突了。第二，重置密码的方法不对（见问题 3），以为改了其实没改。

解决：三步一起做：① custom.ini 里把匿名关掉（`enabled = false`），改完在 .100 上 `systemctl restart grafana`；② 清掉浏览器里 192.168.9.100 这个站点的 Cookie（浏览器设置里搜站点数据删掉，或直接用无痕窗口试）；③ 按问题 3 的正确姿势重置密码。

### 问题 3：Grafana 重置密码不生效（核心坑）

现象：敲了重置密码命令，没报错，但新密码还是登不上。

原因：Grafana 服务正在运行时，它的数据库被自己占着，命令行重置写不进去，等于白改。

解决：**先停服务，再重置，再启动**，顺序不能错。在 FinalShell 点 **.100 标签页**，依次敲：

```bash
systemctl stop grafana
/usr/local/grafana/bin/grafana cli --homepath=/usr/local/grafana --config=/usr/local/grafana/conf/custom.ini admin reset-admin-password <your-password>
systemctl start grafana
```

第二行拆开看：`grafana cli` 是 Grafana 的命令行工具；`--homepath` 和 `--config` 告诉它家目录和配置文件在哪（必须和服务启动时用的一致，不然改的是另一份数据）；`admin reset-admin-password <your-password>` 是把 admin 的密码重置为 <your-password>。

重置完别急着开浏览器，先在 .100 的命令行验证密码对不对：

```bash
sleep 4
curl -s -o /dev/null -w '%{http_code}\n' -u admin:<your-password> http://127.0.0.1:3000/api/user
```

拆开看：`sleep 4` 等服务启动 4 秒；`curl -u admin:<your-password>` 是带账号密码访问；`-o /dev/null` 是把返回内容扔掉不看；`-w '%{http_code}\n'` 是只打印 HTTP 状态码。看到 **200** 就是密码对了（200 = 请求成功）。

再验证免登录关没关（还在 .100 上敲）：

```bash
curl -s -o /dev/null -w '%{http_code}\n' http://127.0.0.1:3000/api/dashboards/home
```

这次不带账号密码，看到 **401** 就对了。401 是「未授权」，说明不登录看不了，匿名确实关着。

### 问题 4：Prometheus targets 里某台是 DOWN

现象：http://192.168.9.100:9090/targets 里某台不是绿色 UP。

解决：分两段查。先点 FinalShell 里那台机器的标签页，看探头起没起：`systemctl status node_exporter`，不是 running 就 `systemctl start node_exporter` 再看。再回到 .100 标签页测网络通不通：`curl http://192.168.9.101:9100/metrics | head`（IP 换成 DOWN 的那台）。探头没起就启动探头；探头起了但 curl 不通，查 prometheus.yml 里 IP 写错没有、防火墙拦没拦。

### 问题 5：Grafana 面板没数据

解决：别在 Grafana 里瞎点，先分清是哪一层的问题。去 Prometheus 页面（http://192.168.9.100:9090 的 Graph 查询）查 `up{job="node"}`：查不到数据，是 Prometheus 抓取的问题，回问题 4；Prometheus 有数据但 Grafana 没图，是数据源没连对或面板查询语句写错，重新 Save & test 数据源、逐字对照 5.3 的查询语句。

## 面试怎么讲

一句话版：「我部署了 Prometheus 每 15 秒抓 3 台机器的 Node Exporter，Grafana 建了 CPU、内存、磁盘、在线目标的看板。」

展开讲（面试官追问时）：

- 架构：每台装 Node Exporter 暴露 9100，Prometheus 在 .100 集中抓取存时序数据，Grafana 做可视化。都用 systemd 管理、开机自启。
- 和 Zabbix 的区别：Zabbix 强在报警，Prometheus 强在指标采集和趋势分析，云原生场景用得多。
- 踩过的坑：Grafana 运行时重置密码不生效，必须停服务再 reset；匿名免登录会和浏览器残留会话冲突，所以关掉匿名、清 Cookie。CentOS 7 上包下不动，用分片传输把包弄进虚拟机。

## 常用命令速查表

| 干什么 | 命令 |
|---|---|
| 看探头数据 | `curl http://127.0.0.1:9100/metrics \| head` |
| 看 Prometheus 抓取状态 | 浏览器 http://192.168.9.100:9090/targets |
| 查几台在线 | Prometheus 查询框输 `up{job="node"}` |
| 打开仪表盘 | http://192.168.9.100:3000/d/node3（手动新建的以实际地址为准） |
| 检查 Prometheus 配置语法 | `/usr/local/prometheus/promtool check config /usr/local/prometheus/prometheus.yml` 看到 SUCCESS |
| 重启 Prometheus | `systemctl restart prometheus` |
| 重启 Grafana | `systemctl restart grafana` |
| 重启探头 | `systemctl restart node_exporter` |
| 看服务状态 | `systemctl status prometheus`（换服务名即可） |
| 验证 Grafana 密码 | `curl -s -o /dev/null -w '%{http_code}\n' -u admin:<your-password> http://127.0.0.1:3000/api/user` 看到 200 |
| 验证免登录已关 | `curl -s -o /dev/null -w '%{http_code}\n' http://127.0.0.1:3000/api/dashboards/home` 看到 401 |
| 拼分片包 | `cat 分片aa 分片ab ... > 整包.tar.gz` |
| vim 打开文件改 | `vim 文件路径`，按 `i` 编辑，`Esc` 后 `:wq` 保存退出，`:q!` 不保存退出 |

## 附录：一键脚本版对照（只作对照，手动版才是主线）

下面是把服务文件用一条命令整段写进去的写法，效果和正文里用 vim 逐行写完全一样。手动版学会之后，赶时间时可以用这种；但面试被问「服务文件里写了什么」，要能答得上来，所以先按正文手动做一遍。

探头服务文件（3 台都要写，写完都要 `systemctl daemon-reload && systemctl enable node_exporter && systemctl start node_exporter`）：

```bash
cat > /etc/systemd/system/node_exporter.service <<'EOF'
[Unit]
Description=Node Exporter
After=network.target
[Service]
ExecStart=/usr/local/bin/node_exporter
Restart=on-failure
[Install]
WantedBy=multi-user.target
EOF
```

Prometheus 服务文件（只在 .100 写，写完 `systemctl daemon-reload && systemctl enable prometheus && systemctl start prometheus`）：

```bash
cat > /etc/systemd/system/prometheus.service <<'EOF'
[Unit]
Description=Prometheus
After=network.target
[Service]
ExecStart=/usr/local/prometheus/prometheus --config.file=/usr/local/prometheus/prometheus.yml --storage.tsdb.path=/usr/local/prometheus/data
Restart=on-failure
[Install]
WantedBy=multi-user.target
EOF
```

Grafana 服务文件（只在 .100 写，写完 `systemctl daemon-reload && systemctl enable grafana && systemctl start grafana`）：

```bash
cat > /etc/systemd/system/grafana.service <<'EOF'
[Unit]
Description=Grafana
After=network.target
[Service]
ExecStart=/usr/local/grafana/bin/grafana server --homepath=/usr/local/grafana --config=/usr/local/grafana/conf/custom.ini
Restart=on-failure
[Install]
WantedBy=multi-user.target
EOF
```

这段写法的读法：`cat > 文件 <<'EOF'` 是「把下面直到单独一行 EOF 为止的内容，全部写进这个文件」。注意它会**覆盖**文件原有内容，所以只适合写这种新建的服务文件；prometheus.yml 那种要在原内容上改的，还是按正文 2.2 用 vim 改，不要整段覆盖。

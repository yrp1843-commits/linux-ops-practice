# Ansible 自动化运维（纯手动操作版）

> 这一版假设你自己坐在电脑前，用 FinalShell 一步步手动做。Ansible 本身是自动化工具，但**准备工作全部手动**：每个文件都用 vim 亲手打开、逐行写入、保存，再用命令检查。不要只复制一键写文件的命令——面试时你要能说清每个文件在哪、每行写的是什么、改错了去哪一行改。
>
> 除非特别标注，**所有操作都在原机 192.168.9.100 上敲**。被管的 .101/.102 不用登录进去改任何东西。

## 这个技术是干什么的，为什么要用它

先想一个场景：你管着 3 台服务器，要给每台都建一个用户、改一个配置文件。手动做就是登录第 1 台敲一遍，登录第 2 台再敲一遍，第 3 台再敲一遍。3 台还行，要是 30 台、300 台呢？敲到手软不说，还容易漏一台、敲错一台，出了问题都不知道哪台和别人不一样。

Ansible 就是解决这个的：你坐在原机 .100 上敲一条命令，3 台机器同时执行同样的操作。它有两个特别省事的特点：

- **被管的机器不用装任何东西**，只要能 SSH 登录就行。很多批量管理工具要在每台机器上装个客户端，Ansible 不用，这是它受欢迎的主要原因。
- **能重复执行不出错（幂等）**：同样的任务跑两遍，第二遍发现「已经是想要的样子了」就什么都不改。不会因为多跑一遍就建出两个用户、把配置改坏。

打个比方：手动运维是挨个教室通知事情；Ansible 是广播站——你在广播室说一遍，所有教室同时听到、同时照做。清单（inventory）是「哪些教室要听广播」的名单，剧本（playbook）是「要通知的事情清单」，写好存起来，以后一键重播。

为什么运维要学：批量装软件、批量改配置、批量查状态，是运维日常最高频的工作。Ansible 是这类工具里最主流的，面试几乎必问，尤其是「什么是幂等」「清单有什么用」。

## 我们要做成什么样

3 台机器（CentOS 7.9）：原机 192.168.9.100 当「广播站」，管它自己和 web01（192.168.9.101）、web02（192.168.9.102）。

做完之后是这样：

- 原机装好 Ansible 2.9.27。
- 原机能 SSH 免密登录 3 台（不用输密码）。
- 清单文件 `/root/ansible/hosts` 里有个 web 组，包含 3 台。
- 一条命令能同时查 3 台状态。
- 剧本 `/root/ansible/site.yml` 一键完成三件事：3 台都建 ops 用户、下发 `/etc/motd` 文件、确保 node_exporter 服务在运行。跑第一遍有变化（changed=2），跑第二遍没变化（changed=0），证明幂等。

## 准备工作

- 3 台虚拟机都开机，FinalShell 能以 root 登录原机 .100（后面基本只在 .100 上操作）。
- 知道 3 台的 root 密码（配免密时每台要用一次，之后就不用了）。
- 心里有数：CentOS 7 没有 Python3 和 pip3，别想着用 pip 装 Ansible，走 yum，而且要用归档源（原因见第 1 步和问题部分）。

## 一步步做

> ### 先学会用 vim 改文件（本篇所有文件都这么改）
>
> 后面每个文件都是同一种改法，先把这套动作练熟，后面就只是「打开哪个文件、写入哪几行」的区别：
>
> 1. **打开文件**：在 .100 的 FinalShell 里敲 `vim 完整路径` 回车，例如 `vim /root/ansible/hosts`。文件不存在时 vim 会新建一个空文件打开（屏幕上是空的，左下角会提示 New File 之类）；文件已存在时，打开看到的就是它原来的内容。
> 2. **进入编辑**：刚打开时是「命令模式」，敲键盘不会输入文字。按一下 `i` 键，左下角出现 `-- INSERT --`，这时才能打字/粘贴。
> 3. **退出编辑**：按 `Esc` 键回到命令模式，左下角的 `-- INSERT --` 消失。
> 4. **保存并退出**：在命令模式下敲 `:wq` 回车（w=写入保存，q=退出）。
> 5. **不保存退出**（改乱了想放弃）：按 `Esc` 后敲 `:q!` 回车，刚才的修改全部丢弃，文件恢复原样。
> 6. **删掉一整行**：在命令模式下把光标移到那一行，按两次 `d`（即 `dd`），整行删除。
> 7. **粘贴防缩进乱（可选）**：如果从别处复制文本粘贴进 vim，有时自动缩进会把每行越推越右。粘贴前先按 `Esc` 敲 `:set paste` 回车，再按 `i` 粘贴，粘贴完按 `Esc` 敲 `:set nopaste` 回车恢复。手打逐行输入就用不到这一条。
>
> **YAML 文件（第 5 步的 site.yml）特别提醒：缩进只用空格，绝不用 Tab 键。** YAML 靠每行开头的空格数判断层级，混入 Tab 会直接报语法错。手打时数空格，或者用 `:set paste` 后粘贴再逐行检查缩进。

### 第 1 步：【.100】装 Ansible

干什么：只在 .100 上装，被管的 .101/.102 什么都不用装。

CentOS 7 的 EPEL 官方源已经失效了，直接 yum 装会报 404。我们用 EPEL 归档源（官方把老版本存档的地方）。所以先手动写一个源配置文件，再安装。

**1）手动新建源配置文件**

在 .100 上敲：

```bash
vim /etc/yum.repos.d/epel-archive.repo
```

- 原来是什么：这是个新文件，打开后是空的（什么都没有）。
- 按 `i` 进入编辑，逐行完整写入下面 5 行（每行写完按回车换行）：

```ini
[epel-archive]
name=EPEL Archive
baseurl=https://archives.fedoraproject.org/pub/archive/epel/7/x86_64/
enabled=1
gpgcheck=0
```

逐行解释：

- 第 1 行 `[epel-archive]`：这个源的名字（方括号里是源的 ID），后面安装命令里 `--enablerepo=epel-archive` 指的就是它，两处必须一字不差。
- 第 2 行 `name=EPEL Archive`：给人看的源名称，随便写，不影响功能。
- 第 3 行 `baseurl=https://archives.fedoraproject.org/pub/archive/epel/7/x86_64/`：源的地址。archives 就是「存档」的意思，这是 EPEL 官方把老版本存档的地方；路径里的 `7` 是 CentOS 7，`x86_64` 是 CPU 架构。这一行最长、最容易敲错，写完重点核对。
- 第 4 行 `enabled=1`：启用这个源（1=启用，0=禁用）。
- 第 5 行 `gpgcheck=0`：不校验包签名。归档源的签名对不上，不关掉会装不上，所以这里必须是 0。

- 写完按 `Esc`，敲 `:wq` 回车保存退出，回到命令行。
- 检查写对没有：在 .100 上敲 `cat /etc/yum.repos.d/epel-archive.repo`，屏幕打印出的 5 行应该和上面一模一样，尤其核对第 3 行的网址没有漏字、多空格。写错了就重新 `vim /etc/yum.repos.d/epel-archive.repo` 打开，光标移到错的那一行 `dd` 删掉重写，或按 `i` 直接改那几个字符，再 `Esc` + `:wq`。

**2）安装 Ansible**

确认文件无误后，在 .100 上敲：

```bash
yum install -y ansible --enablerepo=epel-archive
```

- `yum install -y`：安装软件，`-y` 是所有确认问题自动答 yes，不用守着敲。
- `--enablerepo=epel-archive`：明确用刚才手动写的归档源（名字就是文件第 1 行方括号里的那个）。
- Ansible 需要的依赖（sshpass、paramiko、jinja2 等）yum 会自动一起装齐，不用你管。
- 在哪看结果：就在这条命令的输出里，最后一行出现 `Complete!` 表示装完了；中间如果出现 404 或找不到包，先回头 `cat` 检查源文件第 3 行网址（见问题 1）。

**3）验证版本**

在 .100 上敲：

```bash
ansible --version
```

正常看到什么：打印 Ansible 2.9.27 的版本信息（第一行类似 `ansible 2.9.27`）。看到版本号，说明装上了。

### 第 2 步：【.100 上操作，分别连 .100/.101/.102】配 SSH 免密

干什么：Ansible 靠 SSH 登录被管机器执行命令。如果每次都要输密码，批量就无从谈起。所以先配好「免密」：原机生成一对钥匙，把公钥放到 3 台机器上，以后登录自动验证，不问密码。**全程都在 .100 上敲命令，不用登录到 .101/.102 里去改东西。**

**1）在 .100 上生成密钥（交互式，一步步来）**

在 .100 上敲：

```bash
ssh-keygen -t rsa
```

拆开看：`ssh-keygen` 生成密钥；`-t rsa` 是密钥类型。敲完它会依次问你两个问题，**两个都直接按回车**：

- 第一个提示类似 `Enter file in which to save the key (/root/.ssh/id_rsa):`，问私钥存到哪。直接回车，用默认路径 `/root/.ssh/id_rsa`（公钥会自动生成在同目录的 `id_rsa.pub`）。
- 第二个提示类似 `Enter passphrase (empty for no passphrase):`，问要不要给密钥设口令。直接回车（空口令），它还会再问一次 `Enter same passphrase again:`，同样直接回车。**不能设口令**——设了每次用密钥还要输口令，那就白免密了。
- 如果提示 `id_rsa already exists. Overwrite (y/n)?`，说明以前生成过密钥。练习环境可以敲 `y` 回车覆盖重来；不想覆盖就敲 `n` 回车，用已有的那对也行，后面的步骤不变。

在哪看结果：命令跑完会打印一幅字符画（指纹图）和保存路径。想确认文件在不在，在 .100 上敲 `ls ~/.ssh/`，应该能看到 `id_rsa`（私钥，自己留着）和 `id_rsa.pub`（公钥，要发出去的）。

> 另一种写法是一条命令不交互：`ssh-keygen -t rsa -N "" -f ~/.ssh/id_rsa`，其中 `-N ""` 就是「口令为空」，`-f` 指定私钥路径，效果和上面交互式完全一样。两种选一种就行，本文按交互式走，因为你能亲眼看到它问了什么。

**2）把公钥发到 3 台（每台敲一次）**

还是在 .100 上，依次敲这三条（包括原机自己，因为清单里也管它自己）：

```bash
ssh-copy-id root@192.168.9.100
ssh-copy-id root@192.168.9.101
ssh-copy-id root@192.168.9.102
```

`ssh-copy-id` 干的事：登录对方，把你的公钥追加到对方的 `~/.ssh/authorized_keys` 文件里。**每条命令执行时要注意两个提示：**

- 第一次连某台机器时，会问类似 `Are you sure you want to continue connecting (yes/no)?`（是否信任这台机器）。敲 `yes` 回车（必须敲全 yes，只敲 y 不行）。
- 接着问 `root@192.168.9.101's password:`，这时输**那台机器的 root 密码**再回车。**输密码时屏幕上不显示任何字符（连星号都没有），这是正常的**，不是没输进去，照常打完回车就行。密码输错会让你重输，连续错几次会失败，那就检查密码再重敲这条命令。
- 在哪看成功：输出里出现 `Number of key(s) added: 1`，就说明公钥成功加进去了。三台都要看到这一行。
- 如果某台提示 key 已经存在（`All keys were skipped because they already exist` 之类），说明之前发过了，也算成功，不用处理。

> 我们实际操作时，公钥是通过 .100 的临时网页服务分发到克隆机的 authorized_keys，效果完全一样。原理就一句：**公钥放进对方的 `~/.ssh/authorized_keys`，登录就免密。** 面试能说清这句就行。手动练习时用上面的 `ssh-copy-id` 即可。

**3）验证免密通了**

在 .100 上敲：

```bash
ssh root@192.168.9.101 hostname
```

`hostname` 是显示主机名的命令。这句的意思是「SSH 登录 .101 并在它上面执行 hostname」。正常看到什么：**不问密码**，直接返回 web01 的主机名。再顺手把 .100 和 .102 也这样验一遍：

```bash
ssh root@192.168.9.100 hostname
ssh root@192.168.9.102 hostname
```

三台都不问密码、直接返回各自主机名，免密才算全通。哪台还问密码，就回头对那台重敲一次 `ssh-copy-id`。

### 第 3 步：【.100】手动写清单 inventory

干什么：清单就是「管哪些机器、怎么连」的名单文件。以后加机器、减机器只改这个文件，命令和剧本都不用动——这是清单最大的价值。

**1）先建目录**

在 .100 上敲：

```bash
mkdir -p /root/ansible
```

`mkdir -p` 是建目录，`-p` 表示目录已存在也不报错。清单和剧本都放在 `/root/ansible/` 下，集中好找。敲完没有输出就是成功了（Linux 很多命令成功时不说话）。

**2）手动新建清单文件**

在 .100 上敲：

```bash
vim /root/ansible/hosts
```

- 原来是什么：新文件，打开是空的。
- 按 `i` 进入编辑，逐行完整写入下面 7 行：

```ini
[web]
192.168.9.100
192.168.9.101
192.168.9.102
[web:vars]
ansible_user=root
ansible_ssh_common_args=-o StrictHostKeyChecking=no
```

逐行解释：

- 第 1 行 `[web]`：组名叫 web。方括号里是组名，下面几行 IP 都是这个组里的机器。机器多了可以再分 `[db]`、`[cache]` 等组，分别下发不同任务。
- 第 2~4 行三台 IP：一行一台，就是 web 组管的三台机器。顺序无所谓，但 IP 不能写错一位。
- 第 5 行 `[web:vars]`：表示下面是 web 组共用的变量（vars 就是 variables 的缩写），组里每台机器都适用。
- 第 6 行 `ansible_user=root`：连接这组机器时都用 root 账号登录。
- 第 7 行 `ansible_ssh_common_args=-o StrictHostKeyChecking=no`：SSH 连接时不校验主机指纹。不加这个，第一次连接会卡在「是否信任这台机器 yes/no」的确认上，批量执行没人敲 yes，就卡死了（见问题 6）。等号后面整段都是参数值，照抄不要改。

- 写完按 `Esc`，敲 `:wq` 回车保存退出。

**3）检查写对没有（两个检查都做）**

先自己核对内容，在 .100 上敲：

```bash
cat /root/ansible/hosts
```

屏幕打印出的内容应该和上面 7 行一模一样，逐行对一遍，尤其三台 IP 和最后一行。写错了就 `vim /root/ansible/hosts` 重新打开改那一行，`Esc` + `:wq` 保存。

再让 Ansible 自己读一遍清单，确认它能认（顺便这也是第 4 步的第一个命令，先在这里验）：

```bash
cd /root/ansible
ansible -i hosts web --list-hosts
```

拆开看：先 `cd /root/ansible` 进入清单所在目录，这样 `-i hosts` 用相对路径就能找到清单文件；`ansible` 是主命令，`-i hosts` 指定用 hosts 这份清单（i 是 inventory 的缩写），`web` 是对 web 组执行，`--list-hosts` 是只列主机、不执行任何东西。

在哪看结果：输出第一行类似 `hosts (3):`，下面列出三台 IP。看到 `(3)` 和三台 IP，说明清单写对了、Ansible 能读。少一台或报错，就回去 `cat hosts` 对内容。

### 第 4 步：【.100】临时命令练手（ad-hoc）

干什么：不用写剧本，一条命令批量执行，日常查状态最常用，这种用法叫 ad-hoc（临时命令）。

**所有命令都在 .100 上敲**，并且先进入工作目录（后面的命令都用相对路径指清单）：

```bash
cd /root/ansible
```

如果 FinalShell 新开了一个窗口、或者不确定自己在哪个目录，先敲 `pwd` 看一眼，显示 `/root/ansible` 才对；不对就重新 `cd /root/ansible`。

**1）测试 3 台连通性**

```bash
ansible -i hosts web -m ping
```

`-m ping` 是用 ping 模块。注意：这个 ping 不是网络 ping，是 Ansible 自己的连通测试——能 SSH 登录、能执行命令，才回 pong。

在哪看结果：输出按机器分段，每台一段，段头是那台 IP。每台都应该看到 `SUCCESS` 字样，段里有 `"ping": "pong"`。3 台都是 SUCCESS/pong 才算全通；哪台是 UNREACHABLE，去看问题 3 的排查顺序。

**2）只对一台执行（把组名换成 IP 就行）**

```bash
ansible -i hosts 192.168.9.101 -a hostname
```

`-a` 后面跟要执行的命令。正常看到什么：只返回一段 .101 的结果，里面是它的主机名。

**3）对清单里所有机器执行（all 是内置组，表示全部）**

```bash
ansible -i hosts all -a hostname
```

正常看到什么：3 台各回自己的主机名，输出按机器分段显示，每段段头标着 IP，一眼能看出哪段是谁的。

**4）大坑提前说：带分号/管道必须加 `-m shell`**

默认用的是 command 模块，它不走 shell，所以命令里带分号、管道会失败。比如 `-a 'hostname; uptime'` 会报错。要用分号管道，必须加 `-m shell`：

```bash
ansible -i hosts web -m shell -a 'hostname; uptime'
```

正常看到什么：每台返回两行结果，第一行主机名、第二行 uptime（开机时长和负载）。记住：**简单命令直接 `-a`，带分号/管道/重定向就加 `-m shell`。**

### 第 5 步：【.100】手动写剧本 playbook

干什么：把「批量建用户、下发文件、确保服务运行」写成剧本文件存起来，以后一键重跑，不用每次拼命令。

**1）手动新建剧本文件**

先确认自己在工作目录（`cd /root/ansible`），然后在 .100 上敲：

```bash
vim /root/ansible/site.yml
```

- 原来是什么：新文件，打开是空的。
- 按 `i` 进入编辑，逐行完整写入下面内容。**这是 YAML 文件，缩进只用空格、不用 Tab**，每行开头的空格数我标在后面的解释里，写的时候数清楚。如果用粘贴，先 `Esc` 敲 `:set paste` 再粘贴，粘完逐行检查缩进（方法见本篇开头的 vim 小框）。

```yaml
- hosts: web
  tasks:
    - name: 创建 ops 用户
      user:
        name: ops
        state: present
    - name: 下发 motd
      copy:
        content: "Managed by Ansible\n"
        dest: /etc/motd
    - name: 确保 node_exporter 运行
      service:
        name: node_exporter
        state: started
        enabled: yes
```

逐行解释（带每行开头的空格数）：

- 第 1 行 `- hosts: web`：**0 个空格**，顶格写。`- ` 表示这是一个剧本（play），`hosts: web` 是对清单里 web 组的 3 台执行。这里引用的就是第 3 步清单里的组名，清单组名改了这里也要改。
- 第 2 行 `  tasks:`：**2 个空格**。tasks 是任务列表，下面每个任务都在它底下。
- 第 3 行 `    - name: 创建 ops 用户`：**4 个空格**，然后 `- ` 表示第一个任务。`name:` 后面是给人看的任务说明，执行时屏幕上显示的就是这句话，写什么都行，但要让人看懂这一步干什么。
- 第 4 行 `      user:`：**6 个空格**。这是模块名，user 模块专门管用户账号。
- 第 5 行 `        name: ops`：**8 个空格**。user 模块的参数：用户名叫 ops。
- 第 6 行 `        state: present`：**8 个空格**，和上一行对齐。`state: present` 表示「确保它存在」——注意这个说法，不是「创建」，而是「确保存在」。已经存在就不动，这正是幂等的来源。
- 第 7 行 `    - name: 下发 motd`：**4 个空格**，第二个任务，和第一个任务的 `- name:` 对齐。
- 第 8 行 `      copy:`：**6 个空格**。copy 模块专门写文件/下发文件。
- 第 9 行 `        content: "Managed by Ansible\n"`：**8 个空格**。文件内容就是引号里这句，`\n` 是换行符（让文件末尾有个换行）。引号要保留。
- 第 10 行 `        dest: /etc/motd`：**8 个空格**。dest 是 destination（目的地）的缩写，文件写到每台机器的 `/etc/motd`。/etc/motd 是登录时显示的提示文件，写上 Managed by Ansible，以后谁登录都知道这台机器是 Ansible 管的。
- 第 11 行 `    - name: 确保 node_exporter 运行`：**4 个空格**，第三个任务。
- 第 12 行 `      service:`：**6 个空格**。service 模块专门管系统服务。
- 第 13 行 `        name: node_exporter`：**8 个空格**。服务名，是上一篇装的监控探头，正好拿它练。
- 第 14 行 `        state: started`：**8 个空格**。确保服务在运行状态（没在跑就启动它，在跑就不动）。
- 第 15 行 `        enabled: yes`：**8 个空格**。确保开机自启。

缩进规律总结，写的时候对照数：`tasks:` 是 2 空格，tasks 下面每个任务的 `- name:` 是 4 空格，任务里的模块名（user/copy/service）是 6 空格，模块的参数是 8 空格。**同级必须对齐、只用空格不用 Tab。**

写法坑：YAML 靠缩进表示层级。我们试过内联写法（把参数挤在一行）报错，改成上面这种展开写法（每行一个参数）才跑通。写 YAML 就老老实实展开写，别图省事挤一行。

- 写完按 `Esc`，敲 `:wq` 回车保存退出。
- 检查内容：在 .100 上敲 `cat /root/ansible/site.yml`，逐行对一遍内容和缩进（重点看每行开头空格是不是 0/2/4/6/8 的规律）。

**2）先检查语法，再正式跑**

在 .100 上（确认在 `/root/ansible` 目录）敲：

```bash
ansible-playbook -i hosts site.yml --syntax-check
```

`--syntax-check` 是只检查剧本语法对不对、不真正执行。正常看到什么：输出一行 `playbook: site.yml`，没有报错，就说明 YAML 语法没问题，可以正式跑了。如果报语法错，报错信息会指出第几行有问题——记下行号，`vim /root/ansible/site.yml` 打开改那一行附近（多半是缩进空格数不对或混进了 Tab），`Esc` + `:wq` 保存后重新跑 `--syntax-check`，直到不报错为止（详见问题 5）。

### 第 6 步：【.100】执行剧本，跑两遍看幂等

**1）第一遍正式执行**

在 .100 上敲（先 `cd /root/ansible` 确认目录）：

```bash
cd /root/ansible
ansible-playbook -i hosts site.yml
```

`ansible-playbook` 是执行剧本的命令，`-i hosts` 指定清单，最后是剧本文件名。

在哪看结果、看什么：

- 输出先按任务分段：每个任务一段，段头是 `TASK [创建 ops 用户]` 这样的任务名（就是剧本里 `name:` 写的那句话），段里每台一行结果。行里标着 `changed:` 的表示这台这次真的被改动了，标着 `ok:` 的表示本来就符合要求、没动。
- 最后有一段 `PLAY RECAP` 汇总，每台一行，类似 `192.168.9.100 : ok=4 changed=2 unreachable=0 failed=0`。**ok 和 changed 的数字就在这一行里看**：ok 是成功任务数，changed 是「这次真的改动了」的数量，unreachable/failed 应该是 0。
- 为什么 changed 是 2？建 ops 用户是新变化、下发 motd 是新变化，node_exporter 本来就在运行、没变化，所以 2 个变化。三台应该都是 `ok=4 changed=2`。

**2）马上原样再跑第二遍**

还是在 .100、同一目录，再敲一遍一模一样的命令：

```bash
ansible-playbook -i hosts site.yml
```

在哪看结果：还是看最后 `PLAY RECAP` 段每台那一行。正常看到什么：每台 `changed=0`（ok 还是 4）。这就是**幂等**：同样的剧本重复执行，结果不变。Ansible 每个任务执行前先检查现状，已经符合要求就不动手。所以剧本可以放心反复跑，不会重复建用户、不会把配置改坏。面试必问，必须能讲清。

**3）验证成果真的落到 3 台了**

在 .100 上（`/root/ansible` 目录）敲：

```bash
ansible -i hosts web -a 'cat /etc/motd'
ansible -i hosts web -a 'id ops'
```

正常看到什么：第一条 3 台都返回 `Managed by Ansible`；第二条 3 台都能查到 ops 用户的信息（类似 `uid=...（ops）...`）。这证明剧本不是只在 .100 上生效，而是真的下发到了每台机器。

## 怎么验证做成功了

逐条对（都在 .100 上敲，后四条先 `cd /root/ansible`）：

1. `ansible --version` 显示 2.9.27 —— 装上了。
2. `ssh root@192.168.9.101 hostname` 不问密码直接返回 —— 免密通了。
3. `cd /root/ansible && ansible -i hosts web --list-hosts` 显示 3 台 —— 清单对。
4. `ansible -i hosts web -m ping` 3 台 SUCCESS/pong —— 3 台都能管。
5. 剧本第一遍 PLAY RECAP 每台 changed=2、第二遍 changed=0 —— 任务生效且幂等。
6. `ansible -i hosts web -a 'cat /etc/motd'` 3 台都是 Managed by Ansible，`id ops` 3 台都有 —— 成果落到每台机器。

## 遇到的问题和怎么解决的

### 问题 1：yum 装 Ansible 报 404 / 找不到包

现象：`yum install -y ansible --enablerepo=epel-archive` 报错，提示源访问不了或没有这个包。

原因：CentOS 7 已停止维护，EPEL 官方源失效了。老系统的源失效是常态，我们在 Prometheus、Docker 那两篇也都撞上过。

解决：用 EPEL 归档源。先检查源文件写对没有——在 .100 上敲 `cat /etc/yum.repos.d/epel-archive.repo`，逐行核对，尤其第 3 行网址 `baseurl=https://archives.fedoraproject.org/pub/archive/epel/7/x86_64/` 有没有敲错字、漏斜杠。写错了就 `vim /etc/yum.repos.d/epel-archive.repo` 打开，光标移到错的那一行改（或 `dd` 删行重写），`Esc` + `:wq` 保存，再重敲安装命令。提醒：清华的 EPEL 路径我们试过也是 404，别在那上面浪费时间，直接用归档源。

### 问题 2：没有 Python3/pip3，想 pip 装 Ansible

现象：想用 pip install ansible，发现机器上根本没有 pip3。

原因：CentOS 7 自带的是老 Python，没有 Python3 和 pip3，Ansible 新版本又要求 Python3。

解决：别折腾 pip。按第 1 步手动写归档源文件、yum 装 2.9.27，依赖自动装齐，够用。老系统上选「能装上的版本」比追新版本重要。

### 问题 3：ansible ping 某台报 UNREACHABLE

现象：ping 模块测试时某台不是 SUCCESS，而是 UNREACHABLE（连不上）。

解决：按顺序查三样（都在 .100 上敲）。① 手动 `ssh root@那台IP`，看免密通不通——还问密码或连不上，就是公钥没发过去，回第 2 步对那台重敲 `ssh-copy-id root@那台IP`（注意第一次问 yes/no 时敲 `yes`、问密码时输那台 root 密码，输密码屏幕不显示字符是正常的），看到 `Number of key(s) added: 1` 再回来重试。② `ping 那台IP`，看网络通不通、虚拟机开没开机。③ `cat /root/ansible/hosts` 看清单里 IP 有没有写错，写错就 `vim /root/ansible/hosts` 打开改那一行，`Esc` + `:wq` 保存。Ansible 连不上基本就是这三样之一。

### 问题 4：命令带分号/管道就失败

现象：`ansible -i hosts web -a 'hostname; uptime'` 报错，单独执行 hostname 又没事。

原因：Ansible 默认用 command 模块执行 `-a` 后面的命令，command 模块不经过 shell，分号、管道（|）、重定向（>）这些 shell 语法它不认，会当成命令的一部分传过去，自然失败。

解决：加 `-m shell`，明确用 shell 模块（在 .100、`/root/ansible` 目录敲）：

```bash
ansible -i hosts web -m shell -a 'hostname; uptime'
```

记住分工：简单单个命令用默认 command（更安全），需要 shell 语法才用 shell 模块。

### 问题 5：剧本报 YAML 语法错

现象：ansible-playbook 一运行就报语法错误，任务一个都没执行。

原因：YAML 对格式极其敏感。我们踩过两个：参数内联挤一行写报错；缩进不对齐也会报错。Tab 缩进同样不行。

解决：

1. 先在 .100、`/root/ansible` 目录敲 `ansible-playbook -i hosts site.yml --syntax-check`，只查语法不执行，看报错指出第几行。
2. `vim /root/ansible/site.yml` 打开文件（打开看到的是现在的内容），对照第 5 步的缩进规律逐行数空格：`tasks:` 2 空格、任务 `- name:` 4 空格、模块名 6 空格、参数 8 空格；参数全部展开写、每行一个，别挤一行；确认没有 Tab（光标移到行首，Tab 会跳一大截，空格是一格一格走的）。
3. 改错的那一行：按 `i` 编辑改，或光标移到那一行 `dd` 删掉、按 `i` 重新敲这一行。改完 `Esc` + `:wq` 保存。
4. 重新敲 `--syntax-check`，不报错了再正式执行。一次只改一处、改完就验，别一次改一堆，不然不知道是哪处改好的。

### 问题 6：第一次连接卡在 yes/no 确认

现象：执行 Ansible 命令卡住不动，或报主机指纹校验相关错误。

原因：SSH 第一次连一台新机器会问「是否信任这台机器」，手动登录时你敲 yes 就行，但 Ansible 批量执行没人敲，就卡住了。

解决：清单里加上不校验指纹那一行。手动改法：在 .100 上敲 `vim /root/ansible/hosts` 打开清单（打开看到的是现在的内容），确认文件末尾有 `[web:vars]` 段；如果没有这一行，就把光标移到文件最后一行，按 `i`，回车新起一行，写入 `ansible_ssh_common_args=-o StrictHostKeyChecking=no`（如果连 `[web:vars]` 段都没有，先写 `[web:vars]` 一行，再写这一行，并确认 `ansible_user=root` 也在）。写完 `Esc` + `:wq` 保存，`cat /root/ansible/hosts` 核对一遍，再重跑刚才卡住的命令。这行的意思是 SSH 不校验主机指纹、不问确认。练习环境可以这么干，生产环境要更谨慎。第 3 步按本文写清单时这一行已经写了，正常不会撞上这个问题；撞上了多半是清单里漏写或写错了这一行。

## 面试怎么讲

一句话版：「我用 Ansible 2.9 通过 SSH 免密批量管理 3 台机器，写了 inventory 分组和 playbook 批量建用户、下发配置、保服务运行，跑两遍第二遍 changed=0 验证了幂等。」

展开讲（高频追问）：

- **什么是幂等？** 同一操作执行一次和多次结果相同。Ansible 任务是「声明想要的状态」（state: present 是确保存在），执行前先检查现状，符合就不动手。我们剧本第二遍 changed=0 就是证据。
- **inventory 有什么用？** 定义管哪些机器、怎么分组、用什么账号连。增减机器只改清单，命令和剧本不动；剧本里 hosts: web 引用的就是清单组名。
- **Ansible 为什么不用在被管机器装客户端？** 它通过 SSH 登录过去执行，靠的是系统自带的 SSH，所以被管端零安装。
- **command 和 shell 模块区别？** command 不走 shell，不支持分号管道；需要 shell 语法用 shell 模块。
- 踩过的坑：CentOS 7 源失效用 EPEL 归档源；YAML 缩进和内联写法报错，改展开写法。

## 常用命令速查表

| 干什么 | 命令 |
|---|---|
| 看版本 | `ansible --version` |
| 列清单里 web 组的机器 | `ansible -i hosts web --list-hosts` |
| 测 3 台连通 | `ansible -i hosts web -m ping` |
| 对一组执行简单命令 | `ansible -i hosts web -a hostname` |
| 对全部机器执行 | `ansible -i hosts all -a hostname` |
| 只对一台执行 | `ansible -i hosts 192.168.9.101 -a hostname` |
| 带分号/管道执行 | `ansible -i hosts web -m shell -a 'hostname; uptime'` |
| 只查剧本语法不执行 | `ansible-playbook -i hosts site.yml --syntax-check` |
| 执行剧本 | `ansible-playbook -i hosts site.yml` |
| 验证 motd 下发 | `ansible -i hosts web -a 'cat /etc/motd'` |
| 验证 ops 用户 | `ansible -i hosts web -a 'id ops'` |
| 生成密钥（交互式） | `ssh-keygen -t rsa`（两个提示都直接回车） |
| 发公钥配免密 | `ssh-copy-id root@192.168.9.101` |
| 源配置文件 | /etc/yum.repos.d/epel-archive.repo |
| 清单文件 | /root/ansible/hosts |
| 剧本文件 | /root/ansible/site.yml |

> 上面命令默认在 .100 的 /root/ansible 目录下执行（先 `cd /root/ansible`），这样 `-i hosts` 才能找到清单。

## 附录：一键版对照（可选，熟练后再用）

下面是和正文手动版等价的一键写法，方便你以后熟练了快速重建环境。**第一次练习请走正文手动版**，把每个文件亲手写一遍；一键版只是对照参考，不要代替理解。

源配置文件一键写（对应第 1 步手动写的 5 行）：

```bash
cat > /etc/yum.repos.d/epel-archive.repo <<'EOF'
[epel-archive]
name=EPEL Archive
baseurl=https://archives.fedoraproject.org/pub/archive/epel/7/x86_64/
enabled=1
gpgcheck=0
EOF
yum install -y ansible --enablerepo=epel-archive
```

免密一键版（对应第 2 步，`-N ""` 是空口令；ssh-copy-id 时仍要手动敲 yes 和输密码）：

```bash
ssh-keygen -t rsa -N "" -f ~/.ssh/id_rsa
ssh-copy-id root@192.168.9.100
ssh-copy-id root@192.168.9.101
ssh-copy-id root@192.168.9.102
```

清单一键写（对应第 3 步手动写的 7 行）：

```bash
mkdir -p /root/ansible
cat > /root/ansible/hosts <<'EOF'
[web]
192.168.9.100
192.168.9.101
192.168.9.102
[web:vars]
ansible_user=root
ansible_ssh_common_args=-o StrictHostKeyChecking=no
EOF
```

剧本一键写（对应第 5 步手动写的 site.yml，缩进空格数不变）：

```bash
cat > /root/ansible/site.yml <<'EOF'
- hosts: web
  tasks:
    - name: 创建 ops 用户
      user:
        name: ops
        state: present
    - name: 下发 motd
      copy:
        content: "Managed by Ansible\n"
        dest: /etc/motd
    - name: 确保 node_exporter 运行
      service:
        name: node_exporter
        state: started
        enabled: yes
EOF
cd /root/ansible
ansible-playbook -i hosts site.yml --syntax-check
ansible-playbook -i hosts site.yml
ansible-playbook -i hosts site.yml
```

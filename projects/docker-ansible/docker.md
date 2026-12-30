# Docker 容器

## 这个技术是干什么的，为什么要用它

先想一个场景：你写好一个网站，要放到服务器上跑。你得先装 nginx、改配置、放网页文件，折腾半天。换一台服务器，又得从头折腾一遍，还可能因为版本不一样出各种怪问题。「在我机器上明明能跑」这句话，就是这么来的。

Docker 解决的就是这个：把网站连同它需要的环境（比如 nginx）一起打包成一个**镜像**，镜像搬到哪台机器，一条命令就能原样跑起来，跑起来的那个东西叫**容器**。

打个比方：虚拟机像一整栋房子，里面有水电煤气（完整操作系统），盖一栋很慢很占地。容器像集装箱，箱子里装好你要的货，吊车一吊就走，放到哪艘船上都一样，几秒钟就能开箱使用。

为什么运维必须会：现在公司部署应用基本都是容器化，一条命令启动、挂了自动重启、换机器不用重装环境。面试问部署，Docker 是必答题。

几个词先分清，后面不晕：

- **镜像（image）**：打包好的模板，只读的。好比菜谱 + 预制菜包。
- **容器（container）**：镜像跑起来的实例。好比按菜谱做出来的一盘菜。同一个镜像可以跑出很多个容器。
- **Dockerfile**：打包说明书，写清「以什么为底、把什么文件放进去」。
- **仓库/镜像源**：存放镜像的地方，`docker pull` 就是从那里下载镜像。

## 我们要做成什么样

在原机 192.168.9.100（CentOS 7.9）上：

- 装 Docker 24.0.7，配国内镜像源，开机自启。
- 拉官方 nginx 小镜像（nginx:alpine，alpine 是超小体积的版本）。
- 自己写一个网页 + Dockerfile，打包成自己的镜像 myweb:v1。
- 用这个镜像启动容器 myweb，把虚拟机的 8088 端口接到容器的 80 端口，容器挂了自动重启。
- 最后在自己电脑浏览器打开 http://192.168.9.100:8088/ ，看到自己写的页面。

## 准备工作

这一篇是**纯手动操作版**：假设你自己坐在电脑前，用 FinalShell 一步步敲、一行行改文件，不用一键脚本。全部操作都在原机 **192.168.9.100** 上完成，最后一步才切回自己电脑的浏览器看结果。

开始前先确认这几样：

1. **原机 .100 已开机**，你能在 FinalShell 里以 root 登录 192.168.9.100。后面所有命令都敲在 FinalShell 里登录 .100 的那个标签页里；如果你同时开了 .101、.102 的标签页，先看清标签页标题/地址，别敲错机器。本篇不需要动 .101、.102。
2. **Docker 静态包 `docker-24.0.7.tgz` 已经传进 .100**。为什么用静态包不用 yum 装：CentOS 7 的 yum 源很多失效了，yum 装 Docker 容易卡在源上；静态包就是官方打包好的程序文件，解压就能用，绕开 yum。包传进虚拟机的方法和上一篇一样：外面下好、分片、传电脑、拖进 FinalShell、拼包（我们这次分了两片传）。第 1 步会先让你确认这个包在哪个目录。
3. **自己电脑上留一个浏览器窗口**，最后打开 http://192.168.9.100:8088/ 验证。注意是在自己电脑的浏览器里打开，不是在虚拟机里。
4. **敲命令前先把输入法切到英文**。配置文件里的引号、冒号、括号都必须是英文半角符号，中文全角的 `“ ” ： ，` 写进去，Docker 读不懂，会直接报错。后面每个文件我都会提醒容易敲错的标点。

## 一步步做

> **先学会用 vim 改文件（后面每个文件都按这个套路来）**
>
> 本篇要新建/修改 4 个文件，全部用 vim 手动敲进去，套路完全一样：
>
> 1. 敲 `vim 文件完整路径` 回车，打开文件。例如 `vim /etc/docker/daemon.json`。
> 2. 刚打开时是「看」的状态（叫普通模式），这时敲键盘字母不是输入文字。**先按一下 `i` 键**，左下角出现 `-- INSERT --`（插入），这时才能打字。
> 3. **新建文件打开是空的**，什么都没有，这是正常的。按 `i` 后把文档里给的内容逐行敲进去，一行敲完按回车换下一行。
> 4. 敲完按 **`Esc` 键**退出编辑（左下角的 `-- INSERT --` 消失）。
> 5. 然后敲 **`:wq`** 再回车：`w` 是保存（write），`q` 是退出（quit），合起来就是保存并退出，回到命令行。
> 6. 如果敲错了想放弃这次修改、不保存：按 `Esc`，敲 **`:q!`** 回车，文件保持原样。
> 7. 想删掉一整行：先按 `Esc` 回到普通模式，把光标移到那一行，敲 **`dd`**（连按两下 d），整行删掉。
>
> 记住顺序：`vim 路径` → `i` → 逐行输入 → `Esc` → `:wq`。下面每一步我都会把这几步写全，照着做就行。
>
> 小提示：如果敲 `vim` 提示 command not found（命令不存在），把 `vim` 换成 `vi`，上面这些按键用法完全一样。

### 第 1 步【.100】：安装 Docker 静态包

在哪操作：FinalShell 里登录 192.168.9.100 的标签页。

干什么：把 Docker 程序文件放到系统目录里，让 `docker` 命令能用。

先确认静态包在哪。拖进 FinalShell 的文件一般落在 root 的家目录 `/root`，先过去看一眼：

```bash
cd /root
ls docker-24.0.7.tgz
```

- `cd /root`：切到 root 家目录。
- `ls docker-24.0.7.tgz`：确认这个包在当前目录。正常会把文件名打印出来；如果报 No such file or directory，说明包不在 /root，先想想你拖放/拼包时放在哪个目录，`cd` 过去再继续，后面三条命令要在包所在的目录敲。

确认包在之后，解压并安装：

```bash
tar xf docker-24.0.7.tgz
cp docker/* /usr/local/bin/
docker --version
```

- `tar xf`：解压。解压后得到一个 docker 目录，里面是 docker、dockerd 等几个程序文件。
- `cp docker/* /usr/local/bin/`：把 docker 目录里所有文件复制到 /usr/local/bin/。`*` 是通配符，意思是「里面全部」。/usr/local/bin 是系统找命令的目录之一，放进去之后在任何地方敲 docker 都能找到。
- `docker --version`：看版本，验证装上了。

正常看到什么：打印 `Docker version 24.0.7, build ...`。

注意：这一步只是把程序文件放好了，Docker 后台服务还没启动，这时敲别的 docker 命令（比如 `docker ps`）会报连不上后台，别慌，第 3 步启动后就好了。

### 第 2 步【.100】：手动写镜像加速源配置 daemon.json

在哪操作：FinalShell 里登录 192.168.9.100 的标签页。

干什么：Docker 默认去国外仓库拉镜像，慢还容易失败。配两个国内镜像源，拉镜像时自动走快的。配置文件是 `/etc/docker/daemon.json`，我们用 vim 手动把它写出来。

**第 2.1 小步：先建目录。** `/etc/docker` 这个目录默认不存在，目录不存在 vim 就存不了文件，所以先建：

```bash
mkdir -p /etc/docker
```

- `mkdir -p /etc/docker`：建目录。`-p` 是「目录已存在也不报错」，没有这个参数，目录存在时会报个错吓你一跳，其实没事。

**第 2.2 小步：用 vim 打开配置文件。**

```bash
vim /etc/docker/daemon.json
```

原来是什么：这是一个**新文件**，打开后是空的，一片空白，左下角可能显示文件名，这是正常的。

**第 2.3 小步：按 `i` 进入编辑，逐行敲入下面 3 行**（一行敲完按回车）：

```json
{
  "registry-mirrors": ["https://docker.m.daocloud.io", "https://docker.1ms.run"]
}
```

逐个标点提醒（这个文件是 JSON 格式，标点错一个 Docker 就读不了）：

- 第 1 行只有一个左大括号 `{`，第 3 行只有一个右大括号 `}`，两个要成对。
- 第 2 行开头空两格（不空格也能用，但空两格好看、好查错）。
- `"registry-mirrors"`：两边是**英文双引号**，中间是英文连字符 `-`，不是下划线。registry-mirrors 就是「镜像源清单」的意思。
- 后面跟一个**英文冒号** `:`，冒号后面空一格。
- 然后是左中括号 `[`，里面放两个网址，每个网址用英文双引号包起来，两个网址之间用**英文逗号** `,` 隔开（逗号后面空一格）。
- 第二个网址后面**不要加逗号**，直接跟右中括号 `]`。
- 网址里是 `https://`，斜杠是正斜杠 `/`；`docker.m.daocloud.io` 和 `docker.1ms.run` 逐个字母核对，别敲错。写两个源是一个不行自动试另一个。

**第 2.4 小步：保存退出。** 按 `Esc`，敲 `:wq` 回车，回到命令行。

**第 2.5 小步：检查一遍写对没有。**

```bash
cat /etc/docker/daemon.json
```

`cat` 是把文件内容打印出来看。正常看到的应该和上面 3 行一模一样。如果发现敲错了，重新 `vim /etc/docker/daemon.json` 打开，这次文件里已经有内容了：按 `i` 后用方向键移到错处改，或者在普通模式下用 `dd` 删掉错行重敲，改完还是 `Esc` → `:wq`。

改完执行什么生效：**光改文件不生效**。daemon.json 是 Docker 后台程序（dockerd）启动时读的配置。现在 Docker 还没启动，下一步第 3 步启动时它会读这个文件；**以后任何时候再改这个文件，改完必须执行 `systemctl restart docker` 重启 Docker 才生效**，不重启等于没改（这是问题 2 的坑，先记住）。

在哪看结果：第 3 步启动后，用 `docker info` 看镜像源有没有被读进去（第 3 步会写清看哪几行）。

### 第 3 步【.100】：手动写服务文件 docker.service，启动 Docker

在哪操作：FinalShell 里登录 192.168.9.100 的标签页。

干什么：Docker 本体是一个后台服务（dockerd），要让它开机自启、用 systemctl 统一管理。服务文件是 `/etc/systemd/system/docker.service`，这个目录系统里本来就有，不用建目录，直接用 vim 写文件。

**第 3.1 小步：用 vim 打开服务文件。**

```bash
vim /etc/systemd/system/docker.service
```

原来是什么：**新文件，打开是空的**，正常。

**第 3.2 小步：按 `i` 进入编辑，逐行敲入下面 8 行**（一行敲完按回车，空行不用加）：

```ini
[Unit]
Description=Docker
After=network.target
[Service]
ExecStart=/usr/local/bin/dockerd
Restart=on-failure
[Install]
WantedBy=multi-user.target
```

逐行说明和标点提醒：

- `[Unit]`、`[Service]`、`[Install]`：三个段落标题，方括号是英文半角，U、S、I 是大写字母。
- `Description=Docker`：服务的描述名字，`=` 两边不要加空格。
- `After=network.target`：等网络起来之后再启动 Docker。
- `ExecStart=/usr/local/bin/dockerd`：启动时运行 dockerd。注意带 d 的 dockerd 是后台服务，不带 d 的 docker 是你敲的命令工具，命令工具是跟后台服务说话的。路径要和第 1 步复制到的位置对上：`/usr/local/bin/dockerd`，别漏了最后的 d。ExecStart 的 E 和 S 都是大写。
- `Restart=on-failure`：dockerd 挂了自动重启。
- `WantedBy=multi-user.target`：开机时随系统一起启动（配合下面的 enable）。W 和 B 大写，multi-user 中间是连字符 `-`。

**第 3.3 小步：保存退出。** 按 `Esc`，敲 `:wq` 回车。

**第 3.4 小步：让配置生效并启动。** 依次敲这三条：

```bash
systemctl daemon-reload
systemctl enable docker
systemctl start docker
```

- `daemon-reload`：让系统重新读服务文件。刚写的新服务文件，不执行这条，系统还不认识 docker 这个服务。
- `enable`：开机自启。正常会打印一行类似 `Created symlink ...` 的提示，那是成功的意思，不是报错。
- `start`：现在立刻启动。没输出、直接回到命令行，就是启动成功（Linux 里很多命令成功时不说话）。

**第 3.5 小步：确认 Docker 活着、镜像源读进去了。**

```bash
docker info | head -30
```

- `docker info`：看 Docker 的整体信息。`| head -30` 是只看前 30 行，免得刷屏。
- 重点看这几处：
  - `Server Version: 24.0.7` —— 后台服务版本对。
  - `Registry Mirrors:` 这一段下面应该列出你第 2 步写的两个地址：`https://docker.m.daocloud.io/` 和 `https://docker.1ms.run/`（末尾多一个 `/` 是正常的）。**看到这两个地址，说明 daemon.json 写对了、也被读进去了。** 如果这里是空的或没有这两个地址，回去检查 daemon.json 的标点，改完执行 `systemctl restart docker` 再看。

正常看到什么：docker info 能打印出版本、镜像源地址等信息，不报错。能打印出来就说明后台服务活着、命令工具能连上它。如果报 `Cannot connect to the Docker daemon`，说明服务没起来，先敲 `systemctl status docker` 看服务状态和报错。

### 第 4 步【.100】：拉基础镜像 nginx:alpine

在哪操作：FinalShell 里登录 192.168.9.100 的标签页。这一步在哪个目录敲都行，镜像是拉到 Docker 统一管理的地方，不放在当前目录。

干什么：先把官方 nginx 镜像下载下来，后面在它基础上加自己的网页，不用从零做。

```bash
docker pull nginx:alpine
docker images
```

- `docker pull`：下载镜像。`nginx:alpine` 冒号前面是镜像名，后面是标签（版本），alpine 版体积小、下载快。
- `docker images`：列出本机已有的镜像。

输出看什么算成功：pull 过程中会一行行显示下载进度（Downloading / Extracting），**最后出现 `Status: Downloaded newer image for nginx:alpine`**，就是拉成功了。然后 `docker images` 的列表里有一行：REPOSITORY 是 nginx、TAG 是 alpine，后面还有镜像 ID 和大小。

如果 pull 卡住或超时报错，先别反复重试，去看问题 2，多半是镜像源没生效。

### 第 5 步【.100】：手动写网页 index.html 和 Dockerfile

在哪操作：FinalShell 里登录 192.168.9.100 的标签页。

干什么：准备两样东西——要展示的网页，和打包说明书 Dockerfile。都放在 `/root/docker-web` 目录里，而且**两个文件必须在同一个目录**，原因在下面 Dockerfile 那里讲。

**第 5.1 小步：先建目录。**

```bash
mkdir -p /root/docker-web
```

**第 5.2 小步：用 vim 写网页文件。**

```bash
vim /root/docker-web/index.html
```

原来是什么：**新文件，打开是空的**，正常。

按 `i` 进入编辑，逐行敲入下面 2 行：

```html
<h1>Docker OK</h1>
<p>nginx container on CentOS 7</p>
```

- 第 1 行 `<h1>Docker OK</h1>`：一级大标题，浏览器里会显示大字 Docker OK。尖括号 `< >` 是英文半角，`</h1>` 里多一个斜杠，表示标题结束。
- 第 2 行 `<p>...</p>`：一段普通文字。

敲完按 `Esc`，敲 `:wq` 回车保存退出。

**第 5.3 小步：用 vim 写 Dockerfile。**

```bash
vim /root/docker-web/Dockerfile
```

先强调文件名：**就叫 `Dockerfile`，D 是大写，其余小写，没有任何扩展名**（不是 Dockerfile.txt，也不是 dockerfile）。Docker 构建时默认就找这个名字，名字写错它就找不到打包说明书。

原来是什么：**新文件，打开是空的**，正常。

按 `i` 进入编辑，逐行敲入下面 2 行：

```dockerfile
FROM nginx:alpine
COPY index.html /usr/share/nginx/html/index.html
```

两行各是什么意思：

- `FROM nginx:alpine`：以刚才拉的 nginx 镜像为底。意思是「我的镜像 = nginx + 下面加的东西」。FROM 全大写，后面空一格跟镜像名，冒号后面是标签 alpine。
- `COPY index.html /usr/share/nginx/html/index.html`：把文件复制进镜像。COPY 全大写，后面两个路径用空格隔开：前面 `index.html` 是**源文件**，指的是当前目录（构建时所在的目录）里的 index.html——**所以源文件必须和 Dockerfile 放在同一个目录**，不在同目录构建时就会报找不到文件；后面 `/usr/share/nginx/html/index.html` 是**目标位置**，是镜像内部 nginx 放网页的默认目录，复制进去正好覆盖 nginx 的默认首页。注意目标路径是镜像里面的路径，不是虚拟机上的路径，别去虚拟机上找这个目录。

敲完按 `Esc`，敲 `:wq` 回车保存退出。

**第 5.4 小步：确认两个文件都在。**

```bash
ls -l /root/docker-web
```

正常看到什么：列表里有 index.html 和 Dockerfile 两个文件，大小都不是 0。哪个缺了或大小是 0，就重新 vim 那个文件补写。想再核对内容，就 `cat /root/docker-web/index.html` 和 `cat /root/docker-web/Dockerfile` 各看一遍。

改完执行什么生效：这两个文件现在还只是虚拟机上的普通文件，改它们不会自动影响任何东西。下一步 build 时 Docker 才会读 Dockerfile、把 index.html 打包进镜像。

### 第 6 步【.100】：构建自己的镜像

在哪操作：FinalShell 里登录 192.168.9.100 的标签页。**这一步对目录有要求**：必须先切到 Dockerfile 所在的目录再敲 build。

干什么：按 Dockerfile 把网页打包进镜像，生成 myweb:v1。

```bash
cd /root/docker-web
ls
docker build -t myweb:v1 .
docker images
```

- `cd /root/docker-web`：先进到放 Dockerfile 的目录。
- `ls`：先确认一眼，当前目录里确实有 index.html 和 Dockerfile 两个文件，再往下走。看不到就说明目录切错了，先别 build。
- `docker build`：构建镜像。`-t myweb:v1` 是给镜像起名 myweb、版本 v1（t 是 tag 标签的意思）。
- **命令最后那个 `.` 很重要**：`.` 表示「当前目录」，意思是「用当前目录里的 Dockerfile 来构建，并把当前目录当作打包材料范围（COPY 找的 index.html 就在这里）」。漏了这个点会报错，敲的时候别把它当成句号省掉。
- 构建完 `docker images` 确认。

输出看什么算成功：build 过程中会显示 Step 1/2、Step 2/2 两步（正好对应 Dockerfile 的两行），**最后出现 successfully 字样**（类似 `Successfully built ...` 和 `Successfully tagged myweb:v1`），就是构建成功。然后 `docker images` 列表里多了 myweb、标签 v1 这一行，和 nginx:alpine 并排。

如果 build 报 COPY 找不到 index.html，基本就是没在 /root/docker-web 目录里敲，或者 index.html 不在这个目录，回到 `cd` + `ls` 检查。

### 第 7 步【.100】：启动容器

在哪操作：FinalShell 里登录 192.168.9.100 的标签页。这一步在哪个目录敲都行，容器由 Docker 统一管理。

干什么：用 myweb:v1 镜像跑一个容器，并把端口接出来让浏览器能访问。

```bash
docker run -d --name myweb -p 8088:80 --restart unless-stopped myweb:v1
docker ps
```

这条命令参数多，一个个拆：

- `docker run`：用镜像启动一个容器。
- `-d`：后台运行。不加的话终端会被容器占住，你没法敲别的命令。
- `--name myweb`：给容器起名 myweb，以后看日志、停容器都用这个名字，不用记一长串 ID。
- `-p 8088:80`：端口映射，**最容易搞反**。冒号左边 8088 是虚拟机（宿主机）的端口，右边 80 是容器内部 nginx 的端口。意思：访问虚拟机的 8088，自动转到容器的 80。为什么不直接用虚拟机的 80？因为 80 可能被别的服务占着，用 8088 避开冲突。
- `--restart unless-stopped`：自动重启策略。容器挂了、或虚拟机重启后，自动把容器拉起来；只有你手动停掉它时才不重启。
- 最后的 `myweb:v1`：用哪个镜像。

`docker ps` 是看正在运行的容器（ps 就是列进程的老习惯叫法）。

输出看什么算成功：run 命令会打印一长串容器 ID（一串十六进制字符），打印完就回到命令行，这是正常的。然后 `docker ps` 里有一行 myweb，重点看两处：STATUS 是 **Up**（后面跟运行了多久，比如 `Up 5 seconds`），表示容器在运行；PORTS 显示 **`0.0.0.0:8088->80/tcp`**，箭头就表示虚拟机的 8088 转到容器的 80。如果 `docker ps` 里什么都没有，说明容器启动后退出了，去看问题 3。

### 第 8 步【.100 + 自己电脑浏览器】：验证

先在虚拟机里自己测一下，不通就不用去浏览器折腾。

在哪操作：FinalShell 里登录 192.168.9.100 的标签页。

```bash
curl http://127.0.0.1:8088/
docker logs myweb
```

- `curl http://127.0.0.1:8088/`：在虚拟机本机访问 8088。注意这里用 127.0.0.1 是对的，因为你就是在虚拟机里面访问虚拟机自己。看到自己写的 `<h1>Docker OK</h1>` 就说明容器在正常对外服务。
- `docker logs myweb`：看容器日志。里面有 GET 请求、状态码 200，说明刚才 curl 的访问被 nginx 记录到了。

然后切到**自己电脑的浏览器**（不是 FinalShell 里），打开下面这个地址（地址抄对，见问题 1，建议直接复制粘贴别手敲）：

http://192.168.9.100:8088/

正常看到什么：页面显示大标题 Docker OK，下面一行小字 nginx container on CentOS 7。看到这个，整条链路就通了：浏览器 → 虚拟机 8088 → 容器 80 → nginx → 你的网页。

## 怎么验证做成功了

逐条对（前 4 条在 FinalShell 的 .100 标签页里看，第 5 条在自己电脑浏览器里看）：

1. `docker --version` 显示 24.0.7 —— Docker 装上了。
2. `docker info` 的 Registry Mirrors 段能看到 daocloud 和 1ms 两个地址 —— 镜像源配置生效了。
3. `docker images` 里有 nginx:alpine 和 myweb:v1 —— 基础镜像拉到了、自己的镜像构建好了。
4. `docker ps` 里 myweb 是 Up，端口 8088->80；虚拟机里 `curl http://127.0.0.1:8088/` 返回自己的网页 —— 容器在跑、端口映射对、服务正常。
5. 自己电脑浏览器打开 http://192.168.9.100:8088/ 看到 Docker OK 页面 —— 外部能访问，全通。
6. （加分验证）重启虚拟机后，不用手动启动，`docker ps` 里 myweb 自己就在 —— 开机自启 + 自动重启策略生效。

## 遇到的问题和怎么解决的

### 问题 1：浏览器打开 8088 显示不了（地址输错三连，我们真踩过）

现象：容器明明在跑，curl 也通，浏览器就是打不开。

原因：地址输错了，而且错法很典型，记下来以后别再犯：

1. `127.0.0.1:8088` —— 127.0.0.1 永远指「你正在用的这台电脑自己」。在自己电脑浏览器里输这个，访问的是自己电脑的 8088，不是虚拟机，当然打不开。**要访问虚拟机，必须用虚拟机的 IP 192.168.9.100。**（反过来，在虚拟机里 curl 用 127.0.0.1 是对的，因为那时「自己」就是虚拟机。）
2. `192.168.9.100/8088` —— 8088 前面用了斜杠。斜杠后面跟的是路径（哪个页面），端口前面必须是**冒号**。
3. 正确写法：`http://192.168.9.100:8088/` —— 拆开记：http:// 是协议，192.168.9.100 是哪台机器，冒号后面 8088 是哪个端口，最后斜杠是根路径。

解决：直接复制正确地址粘贴到浏览器，别手敲。排查顺序也记住：先在虚拟机里 curl 本机通不通，通了再怀疑浏览器地址，别一上来就怀疑容器。

### 问题 2：docker pull 拉镜像失败或超时

现象：pull 卡住不动或报超时错误。

原因：镜像源没配好或没生效。默认国外源在国内基本拉不动。

解决（都在 FinalShell 的 .100 标签页里操作）：

1. `cat /etc/docker/daemon.json` 看两个源地址和标点写对没有（对照第 2 步逐个核对：英文引号、冒号、方括号、两个网址之间的逗号）。
2. 写错了就 `vim /etc/docker/daemon.json` 改：这次打开文件里有原内容，按 `i` 后移到错处改，整行错了就 `Esc` 后光标移到该行敲 `dd` 删掉重敲，改完 `Esc` → `:wq`。
3. **改完配置必须 `systemctl restart docker` 重启才生效**，光改文件不重启等于没改。
4. 重启后再 `docker info | head -30` 确认 Registry Mirrors 段出现两个地址，然后重新 `docker pull nginx:alpine`。

### 问题 3：容器启动后马上退出，docker ps 里看不到

现象：run 完没报错，但 `docker ps` 是空的。

解决（都在 FinalShell 的 .100 标签页里操作）：`docker ps -a` 看所有容器（包括已退出的），状态会显示 Exited；`docker logs myweb` 看日志找原因。常见原因之一是端口被占：8088 已经被别的程序用了，容器绑不上就退出。查谁占了：`ss -tlnp | grep 8088`（ss 是看端口监听的命令）。要么停掉占端口的，要么换个宿主机端口，比如 `-p 8089:80`，浏览器改访问 8089。改端口重跑前，先 `docker rm -f myweb` 把退出的旧容器删掉，不然同名容器起不来。

### 问题 4：改了网页，浏览器还是旧内容

现象：index.html 改了，刷新浏览器没变化。

原因：镜像是打包好的成品，容器跑的是打包那一刻的网页。你改的是虚拟机上的源文件，镜像里那份没变。所以改网页的正确流程是：改源文件 → 重新打包镜像 → 删旧容器 → 用新镜像重新跑。手动一步步来：

**第 1 小步【.100】：用 vim 改网页。** 在 FinalShell 的 .100 标签页里：

```bash
vim /root/docker-web/index.html
```

打开后文件里是现有的 2 行内容。按 `i` 进入编辑，把第 1 行 `<h1>Docker OK</h1>` 里的文字改成你想要的新标题（比如改成 `<h1>Docker OK v2</h1>`），尖括号和标签别动。改完按 `Esc`，敲 `:wq` 回车保存退出。想确认改对了，`cat /root/docker-web/index.html` 看一眼。

**第 2 小步【.100】：删掉旧容器。**

```bash
docker rm -f myweb
```

`docker rm -f myweb`：强制删除旧容器（f 是 force）。不删旧的，同名新容器起不来；而且旧容器里装的还是旧网页，留着也没用。

**第 3 小步【.100】：重新构建镜像。** 注意先切目录、确认文件在：

```bash
cd /root/docker-web
ls
docker build -t myweb:v1 .
```

`ls` 确认 index.html 和 Dockerfile 都在当前目录；build 最后那个 `.` 是当前目录，别漏。看到 successfully 就是新镜像打好了（镜像名还是 myweb:v1，内容已经换成新网页）。

**第 4 小步【.100】：重新启动容器。** 和第 7 步同一条命令：

```bash
docker run -d --name myweb -p 8088:80 --restart unless-stopped myweb:v1
docker ps
```

确认 `docker ps` 里 myweb 是 Up、端口 8088->80。也可以先在虚拟机里 `curl http://127.0.0.1:8088/` 看返回的是不是新标题。

**第 5 小步【自己电脑浏览器】：强制刷新。** 打开 http://192.168.9.100:8088/ ，按 **Ctrl+F5** 强制刷新（普通刷新可能读浏览器缓存，还是旧页面；Ctrl+F5 是绕过缓存重新向服务器要）。看到新标题，改网页就完成了。

### 问题 5：yum 装 Docker 装不上

现象：yum install docker 报错、找不到包或源失效。

原因：CentOS 7 已停止维护，官方源和很多镜像源都失效了，这是老系统的通病，不只是 Docker。

解决：用静态包安装（第 1 步），解压复制就能用，完全绕开 yum。包进虚拟机用分片传输，方法见上一篇 Prometheus 文档的问题 1。

## 面试怎么讲

一句话版：「我在 CentOS 7 上用静态包装了 Docker 24.0.7、配了国内镜像源，写 Dockerfile 基于 nginx:alpine 构建了自己的镜像，容器映射 8088 端口并设自动重启，浏览器验证通过。」

展开讲：

- 镜像和容器区别：镜像是模板，容器是镜像跑起来的实例，一个镜像能跑多个容器。
- Dockerfile 两行：FROM 指定基础镜像，COPY 把网页放进网站目录；build 出 myweb:v1。
- 端口映射 -p 8088:80：左边宿主机、右边容器，避免和宿主机已有服务抢 80。
- restart 策略 unless-stopped：挂了和重启后自动拉起，手动停的不拉。
- 和虚拟机区别：虚拟机带完整操作系统、重；容器共享宿主机内核、秒起、轻，隔离性弱一些。
- 踩过的坑：CentOS 7 yum 源失效改静态包；拉镜像要配国内源且改完重启；浏览器访问要用虚拟机 IP 不能用 127.0.0.1。

## 常用命令速查表

| 干什么 | 命令 |
|---|---|
| 用 vim 改文件 | `vim 文件路径` → `i` 编辑 → `Esc` → `:wq` 保存退出（`:q!` 不保存，`dd` 删行） |
| 看 Docker 版本 | `docker --version` |
| 看 Docker 信息/镜像源 | `docker info` |
| 拉镜像 | `docker pull nginx:alpine` |
| 看本机镜像 | `docker images` |
| 构建镜像 | `docker build -t myweb:v1 .`（在 Dockerfile 目录里） |
| 启动容器 | `docker run -d --name myweb -p 8088:80 --restart unless-stopped myweb:v1` |
| 看运行中的容器 | `docker ps` |
| 看所有容器（含退出的） | `docker ps -a` |
| 看容器日志 | `docker logs myweb` |
| 停容器 | `docker stop myweb` |
| 删容器 | `docker rm -f myweb` |
| 重启 Docker 服务 | `systemctl restart docker` |
| 查端口被谁占 | `ss -tlnp \| grep 8088` |
| 访问验证 | 浏览器 http://192.168.9.100:8088/ |

## 附录：一键脚本版对照（可选，手动版做熟了再看）

上面手动用 vim 敲的 4 个文件，也可以用 heredoc 一次写完：`cat > 文件 <<'EOF'` 的意思是「把下面几行内容写进文件，直到单独一行的 EOF 为止」。效果和手动敲完全一样，只是快。第一次学建议手动敲，知道每个文件里到底有什么；以后重复部署时可以用这个版本对照。

```bash
mkdir -p /etc/docker
cat > /etc/docker/daemon.json <<'EOF'
{
  "registry-mirrors": ["https://docker.m.daocloud.io", "https://docker.1ms.run"]
}
EOF

cat > /etc/systemd/system/docker.service <<'EOF'
[Unit]
Description=Docker
After=network.target
[Service]
ExecStart=/usr/local/bin/dockerd
Restart=on-failure
[Install]
WantedBy=multi-user.target
EOF

mkdir -p /root/docker-web
cat > /root/docker-web/index.html <<'EOF'
<h1>Docker OK</h1>
<p>nginx container on CentOS 7</p>
EOF
cat > /root/docker-web/Dockerfile <<'EOF'
FROM nginx:alpine
COPY index.html /usr/share/nginx/html/index.html
EOF
```

注意：heredoc 只是省了敲字，后面的生效步骤一步都不能省——daemon.json 改完要 `systemctl restart docker`（首次安装是 daemon-reload + enable + start），index.html 改完要重新 build + 删旧容器 + 重新 run，和手动版完全一样。

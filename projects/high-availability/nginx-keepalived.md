# 11 · Nginx 负载均衡与 Keepalived

## 这个技术是干什么的，为什么要用它

两个技术解决两个问题：

**负载均衡 = 分流。** 一台网站服务器扛不住所有访问，就准备两台后端，前面站一个 Nginx 当分流员：来一个请求给后端 A，下一个给后端 B，轮流来。比喻：超市开两个收银台，门口有人引导排队，哪队短去哪队。

**Keepalived = 备用门牌。** 分流员自己也会挂。Keepalived 让两台 Nginx 共用一个虚拟 IP（VIP），平时 VIP 在主 Nginx 上，主的挂了 VIP 自动漂到备的上面。用户永远访问 VIP 这个门牌号，根本不知道后面换了人。

合起来：用户 → VIP → Nginx 分流 → 两台后端。任意一台后端或一台 Nginx 挂了，网站都不中断。这就是高可用网站的入口层。

## 我们要做成什么样

```
用户访问 http://192.168.9.200/   ← VIP，门牌号
              │
     ┌────────┴────────┐
     ↓                 ↓
.100 Nginx        .102 Nginx     ← 分流员（一主一备，VIP 平时在 .100）
     └────────┬────────┘
         轮流分发
        ┌─────┴─────┐
        ↓           ↓
  .101:8085    .102:8085         ← 后端网站，页面显示自己的 IP
```

后端页面显示自己的 IP，是为了亲眼看到请求被分到了哪台。

先认清每台机器干什么，后面切标签才不会乱：

| 机器 | 角色 | 要写的文件 |
|---|---|---|
| 192.168.9.100 | 分流员（主）+ Keepalived 主 | `lb.conf`、`keepalived.conf` |
| 192.168.9.101 | 后端网站 | `index.html`、`backend.conf` |
| 192.168.9.102 | 后端网站 + 分流员（备）+ Keepalived 备 | `index.html`、`backend.conf`、`lb.conf`、`keepalived.conf` |

注意 .102 身兼两职：它既是后端（8085 端口），又是备用分流员（80 端口），两个配置文件都要写，端口不同、互不冲突。

## 手动操作约定

这篇按「你自己坐在电脑前，一台一台手动做」来写，不用 Ansible 批量代替，也不用一键脚本。每一步都写清在哪台机器做，照着顺序走，不要跳步：

- **切换机器**：FinalShell 顶部有三个连接标签，分别对应 192.168.9.100、192.168.9.101、192.168.9.102（下文简写 .100 / .101 / .102）。做哪台就先点哪个标签；标签名字如果不是 IP，就看标签或窗口标题里显示的 IP，认准了再敲命令。敲之前先看一眼提示符，确认自己在哪台——三台要写的文件长得很像，最容易写错机器。
- **用 vim 写文件**：命令都是 `vim 完整路径`。文件不存在时，vim 会直接新建一个空文件（底部可能显示 `[New File]`），不用提前 `touch`。进 vim 后按下面的顺序操作：
  1. 按 `i` 进入编辑模式，左下角出现 `-- INSERT --`；
  2. 把文档里给的完整内容逐行敲进去（也可以从文档复制、在 FinalShell 里右键粘贴，粘完逐行核对一遍，特别看 IP、端口和大括号）；
  3. 按 `Esc` 退出编辑模式，`-- INSERT --` 消失；
  4. 输入 `:wq` 再按回车，保存并退出，回到命令行。
  - 如果敲错了想全部重来：按 `Esc`，输入 `:q!` 回车，不保存退出，重新 `vim` 打开再写。
  - **Keepalived 的配置文件本来就有默认内容**，打开不是空的。那一步文档里会单独说明怎么先清空再写，别把新内容接在旧内容后面。
- **保存后才生效**：vim 保存只是把文件写到硬盘。Nginx 配置要再执行 `nginx -t && nginx -s reload` 才生效；Keepalived 配置要再执行 `systemctl restart keepalived` 才生效。每步都写了，别漏。
- **每步看结果**：每步末尾都写了「在哪看、正常看到什么」。没看到预期结果就停在这一步排查，不要带着问题往下做。

## 准备工作

- 三台都装了 Nginx 1.25，.100 和 .102 还装了 Keepalived（克隆机自带）。逐台确认一遍：

点 .100 标签，敲：

```bash
nginx -v
systemctl status keepalived
```

`nginx -v` 正常看到 `nginx version: nginx/1.25.x`。`systemctl status` 看 `Active:` 那行，现在没启动、显示 `inactive (dead)` 也没关系（第 4 步才启动），只要不是 `Unit keepalived.service could not be found` 就说明装了。看完按 `q` 退出状态显示，回到提示符。

点 .101 标签，只敲 `nginx -v`，看到 1.25.x 即可（.101 不用 Keepalived）。

点 .102 标签，敲 `nginx -v` 和 `systemctl status keepalived`，确认同 .100，看完按 `q` 退出。

- 确认网卡名。Keepalived 配置里要写网卡名，写错 VIP 绑不上。点 .100 标签敲：

```bash
ip addr
```

找带 `192.168.9.100` 的那段，它所在网卡的名字就是要用的，本实验是 `ens33`。再点 .102 标签敲一次 `ip addr`，确认 .102 的网卡也叫 `ens33`。如果你的不是 ens33，后面两份 keepalived.conf 里的 `interface ens33` 就换成你查到的名字。

- 选一个没人用的 IP 当 VIP：192.168.9.200。确认它没被占用，在 .100 标签里敲：

```bash
ping -c 3 192.168.9.200
```

正常是 ping 不通（超时或 `Destination Host Unreachable`），说明这个 IP 空着、可以用。如果 ping 通了，说明已有设备在用 .200，要换一个空 IP，并把后面所有 192.168.9.200 都换成新选的。

## 一步步做

### 第 1 步：两台后端各放一个页面

**干什么**：.101 和 .102 各当一个后端网站，在 8085 端口提供一个页面，页面上写自己的 IP，这样请求分到哪台一眼能看出来。两台步骤一样，只有页面里写的 IP 不同，逐台做。

#### 1.1 在 .101 上做（点 .101 标签）

先建网站目录：

```bash
mkdir -p /data/www
```

写页面文件，新文件直接 vim 路径新建：

```bash
vim /data/www/index.html
```

按 `i`，敲入一行（写 .101 自己的 IP）：

```html
backend 192.168.9.101
```

`Esc` → `:wq` 回车。

写 Nginx 后端配置：

```bash
vim /etc/nginx/conf.d/backend.conf
```

按 `i`，敲入完整内容：

```nginx
server {
    listen 8085;
    root /data/www;
    index index.html;
}
```

`Esc` → `:wq` 回车。

解释：`listen 8085` 在 8085 端口提供服务（80 端口留给负载均衡）；`root` 是网站文件目录；`index` 是默认打开的文件名。

保存后让配置生效（还是在 .101 标签里）：

```bash
nginx -t && nginx -s reload
```

`nginx -t` 先检查配置语法，看到 `syntax is ok` 和 `test is successful`，后面的 `reload` 才会执行，平滑重载（不断连接）。这是改 Nginx 的标准动作，每次改完配置都这么做。如果 `-t` 报错，它会指出哪个文件第几行有问题，回去 `vim` 那个文件改。

验证后端自己能访问：

```bash
curl -s http://192.168.9.101:8085/
```

正常输出 `backend 192.168.9.101`。输出不对或连不上，先别去 .102，在这台排查（配置没 reload、页面写错机器等）。

#### 1.2 在 .102 上做（点 .102 标签）

建目录：

```bash
mkdir -p /data/www
```

写页面文件：

```bash
vim /data/www/index.html
```

按 `i`，敲入一行（这次写 .102 自己的 IP，别照抄 .101 的）：

```html
backend 192.168.9.102
```

`Esc` → `:wq` 回车。

写 Nginx 后端配置。内容和 .101 的一字不差，但这是另一台机器，必须在 .102 上再写一遍：

```bash
vim /etc/nginx/conf.d/backend.conf
```

按 `i`，敲入：

```nginx
server {
    listen 8085;
    root /data/www;
    index index.html;
}
```

`Esc` → `:wq` 回车。

生效并验证（在 .102 标签里）：

```bash
nginx -t && nginx -s reload
curl -s http://192.168.9.102:8085/
```

`-t` 两行 ok，curl 正常输出 `backend 192.168.9.102`。两台后端都通了，再做分流员。

### 第 2 步：两台 Nginx 配负载均衡

**干什么**：.100 和 .102 各写一份分流配置，在 80 端口接请求，轮流转发给两台后端。两份内容完全相同——因为 VIP 漂到哪台，哪台就要能独立分流，配置必须一模一样——但文件在两台机器上，要逐台各写一遍。

#### 2.1 在 .100 上做（点 .100 标签）

写分流配置，新文件直接 vim 新建：

```bash
vim /etc/nginx/conf.d/lb.conf
```

按 `i`，敲入完整内容：

```nginx
upstream webpool {
    server 192.168.9.101:8085;
    server 192.168.9.102:8085;
}
server {
    listen 80 default_server;
    location / {
        proxy_pass http://webpool;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
    }
}
```

`Esc` → `:wq` 回车。

解释：`upstream webpool` 定义一个后端池，里面两台后端，默认轮流分发（轮询）；`proxy_pass` 把请求转发给后端池；两个 `proxy_set_header` 是把原始域名和用户真实 IP 传给后端，后端记日志时用得上；**`default_server` 很关键**，不加会被 Nginx 自带默认站点抢走 80 端口，见问题 1。

生效（在 .100 标签里）：

```bash
nginx -t && nginx -s reload
```

看到两行 ok 就行，分流效果下一步统一验。

#### 2.2 在 .102 上做（点 .102 标签）

再写一遍同样的文件。注意 .102 上现在已经有 `backend.conf`（8085），这次写的是另一个文件 `lb.conf`（80），两个文件并存，不要覆盖或改动 backend.conf：

```bash
vim /etc/nginx/conf.d/lb.conf
```

按 `i`，敲入和 .100 完全相同的内容：

```nginx
upstream webpool {
    server 192.168.9.101:8085;
    server 192.168.9.102:8085;
}
server {
    listen 80 default_server;
    location / {
        proxy_pass http://webpool;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
    }
}
```

`Esc` → `:wq` 回车。

生效（在 .102 标签里）：

```bash
nginx -t && nginx -s reload
```

看到两行 ok。此时两台分流员都配好了，但用户还只能分别访问 .100 或 .102，VIP 是第 4 步的事。

### 第 3 步：验证分流

**点 .100 标签**，手动把下面这条 curl 敲 4 次（敲一次回车看一次输出）：

```bash
curl -s http://192.168.9.100/
curl -s http://192.168.9.100/
curl -s http://192.168.9.100/
curl -s http://192.168.9.100/
```

正常看到 `backend 192.168.9.101` 和 `backend 192.168.9.102` 交替出现（先出现哪台不一定，但应该轮换），说明 .100 的轮询分流生效。如果 4 次都是同一台，或者出现 Nginx 欢迎页，先看问题 1 和问题 3。

再验备用分流员。**点 .102 标签**，同样手动敲 4 次：

```bash
curl -s http://192.168.9.102/
curl -s http://192.168.9.102/
curl -s http://192.168.9.102/
curl -s http://192.168.9.102/
```

同样应该 .101、.102 交替。注意这里访问的是 .102 的 80 端口（分流），不是 8085（它自己的后端页面），所以输出在两台后端之间轮换才对；如果 4 次全是 `backend 192.168.9.102`，说明请求没走分流、直接打到了后端，检查 lb.conf 写没写对、reload 没 reload。

![轮询后端](images/nginx-round-robin-backends.jpg)

*这张图看什么：连续请求交替返回两台后端的 IP，分流成功。*

### 第 4 步：配 Keepalived（VIP）

**干什么**：.100 是主（MASTER，优先级 100），.102 是备（BACKUP，优先级 90）。两台各写一份 `/etc/keepalived/keepalived.conf`，内容只有三处不同：`router_id`、`state`、`priority`，下面两份完整列出，逐台照自己那份敲。

**重要**：这个文件装 Keepalived 时就自带默认内容，打开不是空的。打开后先清空再写：按 `Esc` 确保在普通模式（刚打开就是普通模式），依次按 `g` `g` 跳到第一行，再按 `d` `G` 删掉全部内容，屏幕变空后按 `i` 开始敲新内容。如果打开发现是空文件，跳过清空直接按 `i`。

**格式注意**：这个老版本 Keepalived 不认一行写完的块，必须像下面这样每项一行、多行写，见问题 2。

逐段意思（先看懂再敲）：

| 配置 | 意思 |
|---|---|
| `router_id` | 这台 Keepalived 的名字，两台取不同值方便区分 |
| `vrrp_script chk_nginx` | 健康检查：每 2 秒看 Nginx 进程在不在，不在就扣 20 分优先级 |
| `state MASTER/BACKUP` | 谁是主谁是备 |
| `interface ens33` | VIP 绑在哪块网卡上（准备工作里确认过的） |
| `virtual_router_id 51` | 这一组 Keepalived 的编号，两台要一致 |
| `priority` | 优先级，高的当主 |
| `authentication` | 两台之间对暗号，防止别人冒充 |
| `virtual_ipaddress` | VIP 本体，192.168.9.200 |
| `track_script` | 把健康检查挂上：Nginx 死了，优先级降低，VIP 自动让给备机 |

#### 4.1 在 .100 上做（点 .100 标签）

打开配置文件：

```bash
vim /etc/keepalived/keepalived.conf
```

先清空旧内容：按 `g` `g`，再按 `d` `G`。屏幕空了按 `i`，敲入 .100 的完整配置：

```ini
global_defs {
    router_id LVS_100
}
vrrp_script chk_nginx {
    script "killall -0 nginx"
    interval 2
    weight -20
}
vrrp_instance VI_1 {
    state MASTER
    interface ens33
    virtual_router_id 51
    priority 100
    advert_int 1
    authentication {
        auth_type PASS
        auth_pass <your-password>
    }
    virtual_ipaddress {
        192.168.9.200/24
    }
    track_script {
        chk_nginx
    }
}
```

`Esc` → `:wq` 回车。

保存后启动并设开机自启（在 .100 标签里）：

```bash
systemctl restart keepalived
systemctl enable keepalived
```

然后看 VIP 在不在本机：

```bash
ip addr show ens33 | grep 192.168.9.200
```

正常看到一行类似 `inet 192.168.9.200/24 scope global secondary ens33`，说明 VIP 已经在 .100 上。如果没有任何输出、直接回到提示符，先等几秒再敲一次；还没有就看日志 `journalctl -u keepalived -n 20` 排查（多半是配置格式，见问题 2），不要先去配 .102。

#### 4.2 在 .102 上做（点 .102 标签）

打开配置文件：

```bash
vim /etc/keepalived/keepalived.conf
```

同样先清空旧内容：按 `g` `g`，再按 `d` `G`，然后按 `i`，敲入 .102 的完整配置（和 .100 只差三处：`router_id LVS_90`、`state BACKUP`、`priority 90`，其余照抄）：

```ini
global_defs {
    router_id LVS_90
}
vrrp_script chk_nginx {
    script "killall -0 nginx"
    interval 2
    weight -20
}
vrrp_instance VI_1 {
    state BACKUP
    interface ens33
    virtual_router_id 51
    priority 90
    advert_int 1
    authentication {
        auth_type PASS
        auth_pass <your-password>
    }
    virtual_ipaddress {
        192.168.9.200/24
    }
    track_script {
        chk_nginx
    }
}
```

`Esc` → `:wq` 回车。

启动并设开机自启（在 .102 标签里）：

```bash
systemctl restart keepalived
systemctl enable keepalived
```

看 VIP 在不在 .102 上：

```bash
ip addr show ens33 | grep 192.168.9.200
```

**正常是没有输出**、直接回到提示符——.102 是备机，VIP 平时在 .100 上，这里看不到才对。如果 .102 上也出现了 VIP，说明两台都自认为是主，检查 .102 的 `state` 是不是写成了 MASTER、`priority` 是不是写错。

最后确认两台 Keepalived 都在运行。还在 .102 标签敲 `systemctl status keepalived`，`Active:` 显示 `active (running)`，按 `q` 退出；再点 .100 标签敲一遍，同样 `active (running)`。到这里入口层搭完：VIP 在 .100，请求经 .100 分流到两台后端。

## 怎么验证做成功了

**验证一：浏览器打开 VIP。** 在自己电脑浏览器打开 http://192.168.9.200/ ，页面显示 backend 加某台 IP；多刷新几次，IP 在 .101 和 .102 之间轮换。看的就是页面正文那行字。

**验证二：模拟主 Nginx 机器故障。** 在 .100 停 Keepalived：

```bash
systemctl stop keepalived
```

等几秒，去 .102 查 VIP：

```bash
ip addr show ens33 | grep 192.168.9.200
curl -s http://192.168.9.200/
```

VIP 出现在 .102 上、curl 还能拿到页面，就是漂移成功，用户无感知。

![VIP 漂移](images/keepalived-vip-drift.jpg)

*这张图看什么：停掉 .100 的 Keepalived 后，VIP 出现在 .102 上，访问正常。*

**恢复**：.100 重新启动 Keepalived，优先级高，VIP 自动漂回来：

```bash
systemctl start keepalived
```

![VIP 恢复](images/keepalived-vip-recovered.jpg)

*这张图看什么：.100 恢复后 VIP 回到 .100。*

## 遇到的问题和怎么解决的

**问题 1：访问 80 端口返回 Nginx 欢迎页，不是后端页面。**
现象：curl .100 返回 Welcome to nginx。
原因：Nginx 自带一个默认站点也监听 80，我们的 lb 配置没声明自己是默认，请求被默认站点接走了。
解决：`listen 80 default_server;` 加上 default_server，明确这个站点接管 80。

**问题 2：Keepalived 启动了但 VIP 不出现。**
现象：两台都没有 VIP，日志里一堆 Unknown keyword。
原因：老版本 Keepalived 解析不了 `authentication { auth_type PASS; auth_pass <your-password> }` 这种一行写法。
解决：所有块都改成多行写法（每项一行），重启后 VIP 正常出现。看日志用 `journalctl -u keepalived -n 20`。

**问题 3：刷新页面 IP 不轮换。**
现象：浏览器刷新几次都是同一台后端。
原因：浏览器复用连接（keepalive），同一连接被分到同一后端。
解决：用 curl 连续请求验证轮询；浏览器里关掉重开或等连接断开再刷新。生产环境这不算故障。

## 面试怎么讲

> 我搭了 Nginx 负载均衡加 Keepalived 高可用入口：后端两台，Nginx upstream 轮询分发，页面显示后端 IP 验证分流；Keepalived 提供 VIP 192.168.9.200，主备两台 Nginx，配了 Nginx 健康检查脚本。模拟故障停掉主节点 Keepalived，VIP 自动漂到备机且访问不中断，恢复后自动漂回。踩过的坑是默认站点抢 80 要加 default_server、老版本 Keepalived 配置必须多行写。

## 常用命令速查表

| 命令 | 干什么 |
|---|---|
| `nginx -t && nginx -s reload` | 查配置并平滑重载 |
| `curl -s http://192.168.9.200/` | 访问 VIP 看分到哪台后端 |
| `ip addr show ens33 \| grep 200` | 看 VIP 在不在本机 |
| `systemctl restart/stop/start keepalived` | 启停 Keepalived |
| `journalctl -u keepalived -n 20` | 看 Keepalived 日志排障 |

## 附录：脚本版对照（简短）

上面手动做的事，用脚本批量做就是：Ansible 或 shell 脚本对 .101/.102 批量建目录、用 `echo "backend 本机IP" > /data/www/index.html` 写页面、把 backend.conf 和 lb.conf 用模板下发到对应机器、批量 `nginx -t && nginx -s reload`；keepalived.conf 同样模板下发（变量只有 router_id、state、priority）后批量重启服务；验证分流用 `for i in 1 2 3 4; do curl -s http://192.168.9.100/; done` 一次跑四遍。手动版和脚本版写出的文件、执行的命令完全一样，区别只是谁来敲、敲几遍——先手动做通一遍理解每步，生产环境再上脚本批量。

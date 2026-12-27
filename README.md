# vps-init-suite

> **纯净无防火墙 · 稳定满速版 Linux VPS 网络调优套件（v1.20.1）**  
> 专为代理节点（3x-ui / Xray / sing-box）与跨境高吞吐低抖动场景设计，**不启用任何防火墙拦截（端口全通）**，按「带宽 + 延迟 + 并发规模 + 物理内存 + 防撞墙软封顶 + Keepalive 场景档位」多维自适应计算内核参数，统一写入单一真源 `/etc/sysctl.d/99-vps-init-suite.conf`，并内置 7 项状态自检、`--check-sysctl` 冲突/来源审计与 `3x-ui` 策略自适应调优。

* **适用系统**：Debian 12 / 13、Ubuntu 22.04 / 24.04、RHEL / AlmaLinux / Rocky 8 / 9
* **适用机型**：512MB / 1C1G 小内存机至大内存高带宽机器，兼容单队列与多核 `mq` 多队列网卡

---

## ✨ 核心特性（v1.20.1）

1. **2.5× BDP 精细窗口算法**：抵消内核元数据开销，新增 **12MB / 24MB** 过渡档；极速档自动启用 `tcp_adv_win_scale=2`（释放 75% 缓冲为可用通告窗口，1C1G 封顶 12MB 仍享 9MB 真实窗口），高并发档保持 `1` 防 OOM。
2. **单一真源 + 备份隔离 + 冲突防覆盖**：所有 sysctl 参数统一幂等写入 `/etc/sysctl.d/99-vps-init-suite.conf`（自动迁移旧版 `99-zzz-vps-init.conf` 等 `z` 前缀覆盖链），残留 `.bak`/`.old` 备份统一归档到 `/var/backups/vps-init-suite/`；运行前动态扫描 `/etc/sysctl.d/*.conf` 与 `/etc/sysctl.conf` 的重复键（重点检查 `tcp_keepalive_*`、`tcp_fastopen`、`nf_conntrack_tcp_timeout_established`、`ip_local_port_range`），默认 `report` **不静默破坏用户规则**，支持按需 `--conflict-action comment` / `archive`。
3. **免重启即时 `fq` + 智能防撞墙单流软封顶（`fq maxrate`）**：针对 200M / 250M / 500M 等中小端口跨洋机房硬限速墙，`smart` 模式自动按 90% 施加单流软封顶压低重传；1G / 近程不限速机器也会立即将 `fq_codel`/`pfifo_fast` 无损切为 `fq`（兼容单队列与多核 `mq` 网卡），无需重启直接生效。
4. **场景化 Keepalive 档位（保留 BBR + `fq` 基线）**：提供 `standard` (`90/10/3`，Emby 默认)、`social` (`30/10/3`，Kakao / TG / LINE 长连接稳态) 与 `fast` (`20/5/3`，超短 NAT 极速保活) 三档，并在自检中自动审计 `3x-ui/Xray` 出站 `sockopt.tcpUserTimeout` 防止与 Keepalive 叠加假死。
5. **Emby 看剧与多图网页深度优化**：多核单接收队列网卡自动启用 **RPS 软中断负载均衡**，防止高码率 4K 视频压爆 CPU0；亚太/跨洋/高并发自适应 `initcwnd`（支持 IPv4/IPv6 双栈同步），`tcp_syn_retries`/`tcp_synack_retries`=`3`、`tcp_retries2`=`10` 降裂图防断流。
6. **智能防覆写 ECS DNS**：自动适配 `systemd-resolved`（开启 0ms 本地缓存并从 `systemd-networkd` / `NetworkManager` 拦截 DHCP 抢占）或 `resolv.conf` 加锁，统一配置 `8.8.8.8` 主用 / `1.1.1.1` 备用。
7. **双栈防黑洞与 MSS 钳制**：自动探测残废 IPv6 并内核禁用，避免 3.6s 超时假死；有效双栈则同步开启 IPv4 `1380` / IPv6 `1340` TCP MSS 钳制防分片。
8. **防爆内存守护、精准授时与全面自检**：按磁盘余量自动创建 1G–2G Swap（跳过 LXC/OpenVZ），为 `x-ui` 注入自适应 `GOMEMLIMIT` / `GOGC` / `OOMScoreAdjust`，限制 `journald` 日志体积，配置 Chrony 毫秒级校时；支持 `--check` 7 项状态报告与 `--check-sysctl` 逐键「最终生效值 vs 预期值 + 最后写入文件」审计。

---

## 🐣 小白零基础教程（完整 4 步）

> **完全不懂命令也没关系**：本脚本**不会开启任何防火墙**（不会误锁 SSH 或代理端口），所有修改前都会自动备份到 `/var/backups/vps-init-suite/`，放心按步骤复制粘贴即可。

### 第 1 步：用 `root` 登录 VPS

SSH 连上服务器后，如果命令行开头不是 `root@...`，先输入下面命令并回车：

```bash
sudo -i
```

### 第 2 步：粘贴一键启动命令（没有 `curl` 会自动安装）

**默认方式（GitHub 直连）：**

```bash
(command -v curl >/dev/null 2>&1 || (apt-get update -qq && apt-get install -y curl) || dnf install -y curl || yum install -y curl) && bash <(curl -fsSL --retry 3 --retry-all-errors "https://raw.githubusercontent.com/jaycen-0502/vps-init-suite/main/init.sh?t=$(date +%s)")
```

**备用镜像（如果上面报 `503` 或连不上 GitHub `raw`，改复制这条 `jsDelivr` 稳定源）：**

```bash
(command -v curl >/dev/null 2>&1 || (apt-get update -qq && apt-get install -y curl) || dnf install -y curl || yum install -y curl) && bash <(curl -fsSL "https://cdn.jsdelivr.net/gh/jaycen-0502/vps-init-suite@v1.20.1/init.sh")
```

> **精简系统无 `apt/dnf` 缓存但自带 `wget` 时**：可改用 `bash <(wget -qO- "https://cdn.jsdelivr.net/gh/jaycen-0502/vps-init-suite@v1.20.1/init.sh")`。

### 第 3 步：看懂主菜单与 5 个提问（不知道怎么选直接一路回车）

启动后会看到主菜单，每一项的作用如下：

| 菜单编号 | 名称 | 作用（什么时候选它） |
| :---: | :--- | :--- |
| **`1`** | 一键全套深度调优 **[推荐]** | **第一次用选 `1`**。自动优化 BBR + `fq` 队列、TCP 缓冲窗口、MSS 防分片、DNS、Swap、`x-ui` 防爆保护与时间同步，并在末尾自动自检。 |
| **`2`** | 运行系统调优状态一键自检 | **只查不改**。输出 7 项体检报告，确认 BBR/`fq`/窗口/`initcwnd`/DNS/MSS/Swap/Chrony 是否生效。 |
| **`3`** | 一键安装 / 更新 3x-ui 面板 | 新机器还没装面板时用来安装或更新 `3x-ui`。 |
| **`4`** | 安全调优 3x-ui Xray 连接策略 | 针对看剧 Emby 或社交长连接安全调整 `policy.levels.0`（修改前用 SQLite 在线备份，异常自动回滚）。 |
| **`5`** | sysctl 单一真源冲突与生效审计 | **只查不改**。逐键对比“实际生效值 vs 预期值”、显示最后一个写入该键的文件路径、查残留 `.bak` 和 `tcpUserTimeout` 风险。 |
| **`0`** | 退出脚本 | 退出菜单。 |

输入 **`1`** 回车后，脚本会依次问 **5 个问题**（括号里是小白快速填法）：

1. **机器带宽 Mbps**：填你的 VPS 套餐带宽数字（如 `250`、`500`、`1000`），不确定直接回车（默认 `500`）。
2. **典型延迟 ms**：填你本地到 VPS 的大概 ping 值——香港/日本/新加坡填 `40`，美西直连填 `160`，美国国际落地机填 `30`，不确定直接回车（默认 `160`）。
3. **并发使用规模**：自用或几百连接以内选 **`1`**（速度优先，默认）；多人大节点 1000–3000+ 连接选 **`2`**（稳态防爆内存优先）。
4. **`fq maxrate` 单流防撞墙软封顶**：直接回车用 **`smart`**（中小带宽跨洋线自动按 90% 封顶降低重传，大带宽/近程不限速）；无硬限速墙的落地机也可填 `off`。
5. **TCP Keepalive 长连接保活档位**：看剧/日常默认回车选 **`standard`**（`90/10/3`）；经常用 **Kakao / Telegram / LINE** 等容易假死的社交长连接选 **`social`**（`30/10/3`）。

*(如果提示发现其他 sysctl 配置文件存在冲突键，默认选 `report` 仅查看最安全；确认要清理旧碎片并由本套件统一接管时，选 `comment` 仅注释冲突键，原文件其他内容都会保留并先备份到 `/var/backups/vps-init-suite/`。)*

### 第 4 步：看懂末尾 7 项体检报告

等待约 20–40 秒后会出现 7 项报告，记住 3 种颜色标签即可：

* **绿色 `[PASS]`**：已完全生效，不用管。
* **黄色 `[WARN]`**：部分需要你留意——
  * 第 2 项提示未切为 `fq`：输入 `reboot` 重启一次 VPS 即可生效。
  * 第 2 项提示 `残留软封顶`：用 `v1.20.1` 重跑一次当前命令即可自动清除。
  * 第 6 项提示 `Xray sockopt tcpUserTimeout=... 风险`：到 `3x-ui` 面板对应的**出站或入站 → 传输 → Sockopt** 中，把 `TCP User Timeout` **留空或改为 `0`**（不需特殊选项也可直接关闭入站 `Sockopt`），保存并重启 `x-ui`。
* **红色 `[FAIL]`**：实际值与预期值不一致，运行 **`--check-sysctl`** 就能一眼看出是哪个文件覆盖了参数。

---

## 🚀 一键执行命令大全（含每条命令作用说明）

> **通用替换说明**：下面所有命令均使用 **`cdn.jsdelivr.net`（锁定 `v1.20.1`）** 以避免 GitHub `raw` 偶发 `503`；若想始终拉取最新 `main`，把 URL 换成 `https://raw.githubusercontent.com/jaycen-0502/vps-init-suite/main/init.sh?t=$(date +%s)` 即可。若系统提示找不到 `curl`，先在命令最前面加上 `(command -v curl >/dev/null 2>&1 || (apt-get update -qq && apt-get install -y curl) || dnf install -y curl || yum install -y curl) && `。

### 1. 一键命令作用速查表

| 你想做什么 | 是否会改系统 | 直接复制的命令 |
| :--- | :---: | :--- |
| **打开交互菜单**（小白首选，自动补装 `curl`） | 按选择 | `(command -v curl >/dev/null 2>&1 \|\| (apt-get update -qq && apt-get install -y curl) \|\| dnf install -y curl \|\| yum install -y curl) && bash <(curl -fsSL "https://cdn.jsdelivr.net/gh/jaycen-0502/vps-init-suite@v1.20.1/init.sh")` |
| **一键默认调优**（等同 `500 160 1 smart standard`，适合美西 500M 懒人直跑） | 会 | `bash <(curl -fsSL "https://cdn.jsdelivr.net/gh/jaycen-0502/vps-init-suite@v1.20.1/init.sh") --auto` |
| **美西 250M 精品线**（12MB 窗口 + `initcwnd 20` + `225Mbit` 防撞墙封顶） | 会 | `bash <(curl -fsSL "https://cdn.jsdelivr.net/gh/jaycen-0502/vps-init-suite@v1.20.1/init.sh") 250 160 1` |
| **美西 500M 常规/Emby**（2G+ 为 24MB / 1C1G 封顶 12MB + `450Mbit` 封顶） | 会 | `bash <(curl -fsSL "https://cdn.jsdelivr.net/gh/jaycen-0502/vps-init-suite@v1.20.1/init.sh") 500 160 1 smart` |
| **美西 500M 社交长连接**（Kakao / TG / LINE 专用，keepalive `30/10/3`） | 会 | `bash <(curl -fsSL "https://cdn.jsdelivr.net/gh/jaycen-0502/vps-init-suite@v1.20.1/init.sh") 500 160 1 smart --keepalive social` |
| **日本 / 香港 / 新加坡 1G**（`initcwnd 32` + 关闭单流封顶 + 近程秒开） | 会 | `bash <(curl -fsSL "https://cdn.jsdelivr.net/gh/jaycen-0502/vps-init-suite@v1.20.1/init.sh") 1000 45 1` |
| **美国 1G 跨洋线**（2G+ 为 32MB / 1C1G 为 12MB + 关闭单流封顶） | 会 | `bash <(curl -fsSL "https://cdn.jsdelivr.net/gh/jaycen-0502/vps-init-suite@v1.20.1/init.sh") 1000 160 1` |
| **大带宽国际落地机（如 5G / 30ms）**（32MB 窗口 + `128KB` 低延迟 + 彻底关闭限速） | 会 | `bash <(curl -fsSL "https://cdn.jsdelivr.net/gh/jaycen-0502/vps-init-suite@v1.20.1/init.sh") 5000 30 1 off` |
| **多人高并发（1000–3000+ 连接）**（收紧单连接窗口防 OOM，稳态优先） | 会 | `bash <(curl -fsSL "https://cdn.jsdelivr.net/gh/jaycen-0502/vps-init-suite@v1.20.1/init.sh") 500 160 2` |
| **清理冲突旧 sysctl 后再调优**（自动备份并注释其他文件中的重复键，保留无关配置） | 会 | 在上述任意调优命令末尾加上 `--conflict-action comment` |
| **仅运行 7 项状态体检**（检查 BBR/`fq`/窗口/`initcwnd`/DNS/MSS/Swap/Chrony） | **只读** | `bash <(curl -fsSL "https://cdn.jsdelivr.net/gh/jaycen-0502/vps-init-suite@v1.20.1/init.sh") --check` |
| **仅审计 sysctl 冲突与来源**（查“生效值 vs 预期值”、最后写入文件、残留 `.bak` 与 `tcpUserTimeout` 风险） | **只读** | `bash <(curl -fsSL "https://cdn.jsdelivr.net/gh/jaycen-0502/vps-init-suite@v1.20.1/init.sh") --check-sysctl` |
| **安全调优 `3x-ui` 连接策略**（支持 `menu\|auto\|social\|stream\|show\|restore`） | 会（自动备份） | `bash <(curl -fsSL "https://cdn.jsdelivr.net/gh/jaycen-0502/vps-init-suite@v1.20.1/init.sh") --xui-policy auto` |
| **单人 4K Emby 串流 `3x-ui` 策略**（放大空闲与缓冲，减少暂停断流） | 会（自动备份） | `bash <(curl -fsSL "https://cdn.jsdelivr.net/gh/jaycen-0502/vps-init-suite@v1.20.1/init.sh") --xui-policy stream` |
| **查看全部命令行帮助** | **只读** | `bash <(curl -fsSL "https://cdn.jsdelivr.net/gh/jaycen-0502/vps-init-suite@v1.20.1/init.sh") --help` |

### 2. 命令语法与多选项组合示例

```bash
# 完整语法:
# init.sh [选项] [带宽Mbps] [延迟ms] [并发档位1|2] [fq策略] [keepalive档位]

# 组合示例：500M 美西中转机 + Kakao/TG 社交长连接 + 自动备份并注释历史冲突 sysctl 键
bash <(curl -fsSL "https://cdn.jsdelivr.net/gh/jaycen-0502/vps-init-suite@v1.20.1/init.sh") 500 160 1 smart --keepalive social --conflict-action comment
```

> **重要提醒**：重跑调优命令时，如果不传 `--keepalive`，默认会回落为 **`standard`（`90/10/3`）**。已经设为 `social`（`30/10/3`）的社交长连接机器，今后重跑时记得带上 `--keepalive social`。

### 3. 常见问题（FAQ）

* **Q1：运行脚本会开启防火墙把我 SSH 锁住吗？**  
  不会。本套件为**纯净无防火墙模式**，只优化内核传输栈、DNS、`tc` 队列与 MSS 包长，不拦截任何端口。
* **Q2：下载脚本提示 `curl: (22) The requested URL returned error: 503` 怎么办？**  
  这是 GitHub `raw.githubusercontent.com` 边缘节点临时限流，直接改用上面表格中的 **`cdn.jsdelivr.net` `@v1.20.1` 链接**，或给 `curl` 加上 `--retry 5 --retry-all-errors --retry-delay 2`。
* **Q3：之前装过旧脚本，`/etc/sysctl.d/` 里乱七八糟会打架吗？**  
  先跑 `--check-sysctl` 只读查看冲突来源；确认无须保留旧规则后，在调优命令末尾加 `--conflict-action comment`（仅注释冲突键，保留其他自定义项）或 `--conflict-action archive`（迁出冲突 `.conf`），所有备份都会隔离存放到 `/var/backups/vps-init-suite/`。
* **Q4：自检里一直报 `Xray sockopt.tcpUserTimeout` 警告怎么办？**  
  这只是**只读提醒**（不会自动改动你的 `3x-ui` 节点配置）。如果在 `3x-ui` 中某条常用出站或入站设置了较小的 `tcpUserTimeout`（如 `3000`–`20000` ms），抖动时会提前掐断连接；将其删除或设为 `0`，保存并重启 `x-ui` 后重跑 `--check-sysctl` 即可消失。
* **Q5：5G 落地机之前误跑过 `500` 档，怎么确认限速已经彻底取消？**  
  `v1.20.1` 已支持在 `off` 模式下自动 `del + replace` 清除残留 `maxrate`；重跑 `5000 30 1 off` 后，看自检第 2 项显示 **`fq/无单流限速`** 即代表已完全解除。

> **提示**：向后兼容 3 参数调用；不传第 4 参数时默认启用 `smart` 策略。如果自检第 2 项提示主网卡当前非 `fq` 队列（常见于全新开机的系统），请执行一次 `reboot` 让 `fq` 队列和 BBR pacing 彻底生效。

---

## ⚙️ 参数说明

| 位置 | 参数名 | 默认值 | 可选值与含义 |
| :--- | :--- | :--- | :--- |
| 第 1 参 | `BW_MBPS` | `500` | VPS 真实出口带宽（单位 `Mbps`，如 `200`、`250`、`500`、`1000`） |
| 第 2 参 | `RTT_MS` | `160` | 到国内典型往返延迟（单位 `ms`：港/日/新填 `35–50`，美西直连填 `160`，国际落地填 `30`） |
| 第 3 参 | `CONN_TIER` | `1` | `1` = 常规/低中并发极速档（≤500 连接，单线程与 4K/8K 视频优先）<br>`2` = 多人高并发稳态档（1000–3000+ 连接，防爆内存与稳态优先） |
| 第 4 参 | `FQ_MAXRATE` | `smart` | `smart` = **智能模式**：`带宽 ≤ 500M 且 延迟 ≥ 100ms` 自动按 90% 带宽封顶，1G+ 大口子或近程不限速<br>`auto` = **强制 90%**：无视带宽/延迟，强制按 `BW_MBPS × 90%` 单流封顶（适合有硬限速墙的 1G 口）<br>`off` = **关闭封顶**：不设置 `maxrate`（如此前挂载过封顶，会自动干净清除）<br>`纯数字` = **自定义 Mbps**：手动指定精确单流软封顶（如 `225`、`450`） |
| 第 5 参 / `--keepalive` | `KEEPALIVE_PROFILE` | `standard` | `standard` = `90/10/3`（Emby 追剧与常规均衡默认）<br>`social`（别名 `kakao`）= `30/10/3`（Kakao / TG / LINE 长连接稳态）<br>`fast` = `20/5/3`（超短 NAT 极速保活，注意勿与过小 `sockopt.tcpUserTimeout` 叠加） |
| `--conflict-action` | `CONFLICT_ACTION` | `report`（交互为 `ask`） | `report` = 仅输出冲突来源，不修改用户文件（默认最安全）<br>`comment` = 备份后仅注释冲突键，保留其他规则<br>`archive` = 迁出冲突 `.conf`（`/etc/sysctl.conf` 仅注释冲突键） |

---

## 📊 常见机型自动匹配速查表

只需传入机器的**真实带宽与延迟**，脚本会自动探测内存并落盘最优组合：

| 常见机型与线路 | 推荐传参 | 自动命中 TCP 上限 | `tcp_notsent_lowat` | `initcwnd` | `fq maxrate` (`smart`) | 适用说明 |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **1C1G · 1G 日本/香港** | `1000 45 1` | **12 MB**（1G 封顶） | `32 KB` | `32` | 关闭 | 近程秒开，吞吐主要受单核加密算力制约 |
| **1C1G · 1G 美国** | `1000 160 1` | **12 MB**（1G 封顶） | `32 KB` | `20` | 关闭 | 单流稳冲 280–300M，多线程吃满且防 OOM |
| **2G+ · 200M 美西** | `200 160 1` | **12 MB** | `64 KB` | `20` | **180 Mbit** | 避开 200M 硬限速墙，低重传满速 |
| **2G+ · 250M 美西** | `250 160 1` | **12 MB** | `64 KB` | `20` | **225 Mbit** | 实测单流 188M+ / 多流 234M+ 且 0.00% 重传 |
| **2G+ · 500M 美西** | `500 160 1` | **24 MB** | `64 KB` | `20` | **450 Mbit** | 满血单流 4K/8K 与低抖动平衡点 |
| **2G+ · 1G+ 亚太** | `1000 45 1` | **16 MB** | `128 KB` | `32` | 关闭 | 亚太近程大口子全速释放 |
| **2G+ · 1G+ 美西** | `1000 160 1` | **32 MB** | `64 KB` | `20` | 关闭 | 跨洋大带宽旗舰配置（若遇墙可加第 4 参 `auto`） |
| **1C1G · 多人高并发** | `500 160 2` | **4 MB**（<100ms 为 2MB） | `16 KB` | `16` | **450 Mbit** | 严格保活防爆内存 |
| **2G+ · 多人高并发** | `500 160 2` | **12 MB** | `32 KB` | `16` | **450 Mbit** | 大内存高并发稳态平衡 |

---

## 🔍 验收与日常排障命令

### 1. 测试 30 秒真实增量 TCP 重传率（避开开机累计误差）

在本地正常播放 4K/8K 视频或跑单线程测速的同时，在 VPS 执行：

```bash
read o1 r1 <<< $(awk '/^Tcp:/{if(++c==1){for(i=1;i<=NF;i++)h[$i]=i}else{print $(h["OutSegs"]), $(h["RetransSegs"])}}' /proc/net/snmp)
echo "开始 30 秒增量采样..." && sleep 30
read o2 r2 <<< $(awk '/^Tcp:/{if(++c==1){for(i=1;i<=NF;i++)h[$i]=i}else{print $(h["OutSegs"]), $(h["RetransSegs"])}}' /proc/net/snmp)
awk -v d_out=$((o2-o1)) -v d_ret=$((r2-r1)) 'BEGIN{printf "30秒增量发包:%d | 增量重传:%d | 真实重传率:%.2f%%\n", d_out, d_ret, (d_out>0?d_ret*100/d_out:0)}'
```

* **健康标准**：优质直连线路正常拉流应在 **`1.5%` 以内**（理想值 `< 0.5%`）。如果某台 1G 端口机器满速时增量重传率超过 `3%`，可重跑脚本并追加第 4 参数 `auto`（或手动微调封顶值）以避开机房上游限速墙。

### 2. 一键核对当前落地状态

```bash
DEV=$(ip -4 route show default | awk '{print $5; exit}')
sysctl net.core.rmem_max net.ipv4.tcp_notsent_lowat net.ipv4.tcp_syn_retries net.ipv4.tcp_congestion_control
ip -4 route show default | head -n1
tc -s qdisc show dev "$DEV"
```

---

## 📁 脚本托管文件清单

| 路径 | 作用 |
| :--- | :--- |
| `/etc/sysctl.d/99-vps-init-suite.conf` | 单一真源核心内核与 TCP/UDP 调优参数（不保留 `99-zzz-*` 覆盖链） |
| `/var/backups/vps-init-suite/` | 统一隔离归档历史 `.bak`/`.old`、旧版套件迁移文件及冲突备份 |
| `/etc/default/vps-init-opt` | 持久化记录当前生效的带宽、RTT、档位、`initcwnd`、`fq maxrate` 等状态 |
| `/usr/local/sbin/vps-init-runtime.sh` | 开机/网卡重载执行的运行时规则（MSS 1380/1340、自适应 `initcwnd`、`fq maxrate`、DNS 纠偏） |
| `/etc/systemd/system/proxy-mss.service` | 开机自启守护服务（同时联动 `/etc/network/if-up.d/99-initcwnd`） |
| `/etc/systemd/system/x-ui.service.d/99-vps-init-opt.conf` | `x-ui` 内存上限、GC、句柄与 OOM 优先级防爆配置 |
| `/etc/systemd/resolved.conf.d/99-vps-init-dns.conf` | `systemd-resolved` 0ms 本地缓存与 ECS DNS 配置 |

---

## 📝 更新日志

### v1.20.1
* **修复 `fq` 关闭限速时残留旧 `maxrate` 的 Bug**：Linux `sch_fq` 的 `fq_change()` 在未传 `TCA_FQ_FLOW_MAX_RATE` 时不会清零旧限速；现切换为 `off`（`FQ_MAXRATE_MBIT=0`）且检测到残留非 `unlimited` 的 `maxrate` 时，会先 `tc qdisc del` 再 `replace` 为无限制 `fq`（同时兼容单队列与多核 `mq` 子队列）。
* **自检第 2 项反向核验**：当预期关闭限速（`FQ_MAXRATE_MBIT=0`）但主网卡仍残留 `maxrate` 时，明确输出 `[WARN] ... (fq/残留软封顶=...)`，不再误报 `[PASS]`；并补充自动化回归测试。

### v1.20.0
* **单一真源与冲突防覆盖**：sysctl 统一幂等写入 `/etc/sysctl.d/99-vps-init-suite.conf`（自动迁移旧版 `99-zzz-vps-init.conf` 等套件文件消除 `z` 前缀覆盖链），运行前动态扫描 `/etc/sysctl.d/*.conf` 与 `/etc/sysctl.conf`（重点标出 `tcp_keepalive_*`、`tcp_fastopen`、`nf_conntrack_tcp_timeout_established`、`ip_local_port_range`），默认 `report` 不静默破坏用户规则，支持 `--conflict-action comment|archive|ask`。
* **备份隔离**：所有残留 `.bak`/`.old` 备份、旧版迁移文件与修改前备份统一归档至 `/var/backups/vps-init-suite/`，不在 `/etc/sysctl.d/` 下留存历史备份。
* **Keepalive 场景档位与 `tcpUserTimeout` 审计**：保留 BBR + `fq` 基线，新增 `--keepalive <standard|social|fast>`（`90/10/3`、`30/10/3`、`20/5/3`），并在 `--check-sysctl` / `--check` 中只读检测 `3x-ui/Xray` `sockopt.tcpUserTimeout` 叠加假死风险。
* **新增 `--check-sysctl`（及主菜单 `5`）**：逐键输出「最终生效值 vs 预期值」与「最后写入文件路径:行号」，校验单文件内部无重复键、无覆盖冲突与无残留 `.bak`；重复执行幂等跳过无多余备份。

### v1.19.9
* **重构 `--xui-policy` 为三档六模式自适应调优**：新增 `--xui-policy [menu|auto|social|stream|show|restore]` 子命令支持，按物理内存与 CPU 核数自动分为**轻量档（<=1500MB）**、**主力档（1501–3500MB）**与**大内存档（>3500MB）**，并细分**多客户/社交稳态档 (`social`/`auto`)** 与 **单人 4K 串流档 (`stream`)**（单核下 `stream` 自动收紧 `bufferSize` 防爆）。
* **SQLite WAL 安全备份与自愈回滚**：采用 `sqlite3.backup()` 在线备份与二次 JSON 校验，写入 `policy.levels.0` 时保留原有 `statsUserUplink` / `statsUserDownlink` / `statsUserOnline` 字段；重启 `x-ui` 失败时自动停止服务、还原备份并清理 `-wal` / `-shm` 后拉起。
* **内存对齐与 `--check` 联动预警**：将 1G `x-ui` `GOMEMLIMIT` 提升对齐至 `450MiB`/`480MiB`（1501–3500MB 保持 `1024MiB`）；`--check` 同步展示当前硬件档位、`GOMEMLIMIT` 与 `policy.levels.0`，当 `MemTotal <= 3500MB` 且 `bufferSize >= 1024` 时高亮警告高并发 GC 卡顿风险。

### v1.19.8
* **3x-ui Xray 连接策略安全调优模块（菜单 `4` / `--xui-policy`）**：自动定位 `x-ui.db` 并用 SQLite `.backup()` 创建带 `PRAGMA integrity_check` 校验的备份，一键应用 Emby + 网页稳态策略（`handshake=8`, `connIdle=600`, `uplinkOnly=2`, `downlinkOnly=10`；`>=1800MB` 内存同步设置 `bufferSize=1024`，`1G` 机器保持默认防 OOM），支持修改前后只读预览、一键恢复备份以及启动异常自动回滚；缺少 `python3` 时自动安装。
* **新增 `--check` 只读自检入口与双栈 `initcwnd` 核验**：自检第 4 项在 `IPV6_ENABLED=1` 时同步核验 IPv4/IPv6 默认路由 `initcwnd`，并支持 `init.sh --check` 直接执行自检。

### v1.19.7
* **免重启即时激活 `fq` 队列**：修正 1G / 亚太近程等 `FQ_MAXRATE=0` 场景下未主动替换默认 `fq_codel`/`pfifo_fast` 队列的问题，运行后即刻生效 BBR + FQ Pacing（兼容单队列及 `mq 0:` 多队列）。
* **Emby 暂停保活与窗口优化**：将 `tcp_keepalive_time` 缩短至 `90s`（`intvl=10`）防止看剧暂停几分钟后 NAT 过期假死；极速档配置 `tcp_adv_win_scale=2` 释放 75% 窗口（高并发档保持 `1`），同步支持双栈 IPv6 默认路由 `initcwnd`。
* **多核单队列网卡 RPS 软中断均衡**：在 `2–32 核` 且仅单接收队列的网卡上自动开启 RPS（`rps_flow_cnt=4096`、`rps_sock_flow_entries=32768`），避免高码率 4K 流媒体压满单核 `CPU0`；自检第 2、3 项新增 `RPS` 与 `ka=90s` 核验。

### v1.19.6
* **MSS 钳制排除环回口（`! -o lo`）**：IPv4 TCP MSS 1380 与双栈 IPv6 TCP MSS 1340 规则统一增加 `! -o lo` 限定（并自动清理旧版未带 `! -o lo` 的规则），防止误伤本机内部回环通信。
* **防断流假死与近程大带宽微调**：新增 `net.ipv4.tcp_retries2 = 10` 避免第三方长连接（如 Emby）重传卡死；大内存极速档在 `BW >= 1000Mbps && RTT <= 50ms` 时将 `tcp_notsent_lowat` 提升至 `128KB`（131072），并同步纳入自检第 3 项与第 5 项校验。

### v1.19.5
* **多队列网卡 `mq 0:` 兼容性修复**：修复多核 VPS 网卡默认无显式句柄 `qdisc mq 0: root` 导致子队列（`:1`, `:2`）无法挂载 `fq maxrate` 的问题。自动为 `root` 赋予显式句柄 `handle 1: mq` 并通过 `tc class show` 精准匹配子队列 class id，彻底解决多队列网卡上 `maxrate` 挂载被静默跳过的报错。

### v1.19.4
* **算法升级**：BDP 计算系数从 `1.5×` 提升至 `2.5×` 以抵消 Linux 元数据开销，新增 `12MB` / `24MB` 精细窗口阶梯；1G 小内存极速档上限优化为 `12MB` 兼顾速度与防爆。
* **防撞墙软封顶**：新增第 4 参数 `FQ_MAXRATE`（默认 `smart`），对 `≤500M` 跨洋线路自动按 90% 施加 `fq maxrate`，兼容 `mq` 多队列网卡，支持 `off` 干净回退。
* **多图网页与大带宽视频优化**：`initcwnd` 改为按延迟与并发档位自适应（`32 / 20 / 16`）；`tcp_syn_retries` / `tcp_synack_retries` 放宽至 `3`；大内存极速档 `tcp_notsent_lowat` 放宽至 `64KB`。
* **自检与修复**：自检第 2 项新增主网卡 `tc qdisc` 实时 `fq` 与 `maxrate` 校验及未生效重启提醒；修复 `/etc/security/limits.d/99-nofile.conf` 通配符格式问题。

### v1.19.3
* 确立四维自适应网络计算框架，集成 `systemd-resolved` 接口级反 DHCP 抢占、自动禁用残废 IPv6、双栈 MSS 1380/1340 钳制及 7 项严格自检报告。

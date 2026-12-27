# Changelog

All notable changes to this project will be documented in this file.

## [v1.20.1] - 2026-12-27

### 修复
- **修复 `off` 模式下残留旧 `fq maxrate`**：Linux 内核 `sch_fq` 的 `fq_change()` 在未收到 `TCA_FQ_FLOW_MAX_RATE` 时会保留原有 `flow_max_rate`（导致 5G 落地机曾因先跑过 450Mbit 限速而在切回 `5000 30 1 off` 后仍被锁死在 `450Mbit`）；现检测到残留非 `unlimited` 的 `maxrate` 且目标为 `FQ_MAXRATE_MBIT=0` 时，自动先 `tc qdisc del` 再 `replace` 为无限制 `fq`（兼容单队列与多核 `mq` 子队列）。
- **自检第 2 项补齐残留限速告警**：`verify_optimization()` 在 `FQ_MAXRATE_MBIT=0` 且网卡仍存在有效 `maxrate` 时输出 `[WARN] ... (fq/残留软封顶=...)`，避免误报 `[PASS]`；并忽略 `maxrate unlimited`。
- **测试覆盖**：在 `tests/init_sysctl_test.sh` 中新增 `mq` / 单队列残留 `450Mbit` 清理、`unlimited` 不误删以及自检反向告警回归测试。

## [v1.20.0] - 2026-12-27

### 新增与优化
- **单一真源与冲突防覆盖**：将 `init.sh` 的 sysctl 写入目标统一为 `/etc/sysctl.d/99-vps-init-suite.conf`，自动迁移旧版套件生成的 `99-zzz-vps-init.conf` 等 `z` 前缀覆盖文件；运行前动态扫描 `/etc/sysctl.d/*.conf`、系统目录及 `/etc/sysctl.conf`（重点关注 `net.ipv4.tcp_keepalive_*`、`net.ipv4.tcp_fastopen`、`net.netfilter.nf_conntrack_tcp_timeout_established`、`net.ipv4.ip_local_port_range`），默认 `report` 仅报告不破坏用户手动规则，提供 `--conflict-action comment|archive|ask` 安全注释或迁出选项；移除写完后用 `sysctl -p` 掩盖高优先级冲突的做法，仅执行 `sysctl --system` 与重启后保持一致。
- **备份隔离**：残留于 `/etc/sysctl.d/` 下的 `.bak`、`.bak.*`、`.old`、`.orig`、`.save`、`*~` 等历史备份及所有 sysctl 修改前备份统一归档至 `/var/backups/vps-init-suite/`。
- **Keepalive 场景档位**：保留 `BBR + fq` 基线，新增 `standard` (`90/10/3`)、`social`/`kakao` (`30/10/3`) 与 `fast` (`20/5/3`) 三档（支持交互第 5 步、第 5 位置参数或 `--keepalive` / `--profile` / `--ka`），并在 `--check-sysctl` / `--check` 中只读审计 `3x-ui/Xray` `sockopt.tcpUserTimeout` 避免叠加导致假死。
- **幂等写入与 `--check-sysctl` 审计（主菜单 `5`）**：写入前校验无内部重复键且内容一致时跳过覆盖与重复备份；`--check-sysctl` 输出「最终生效值 vs 预期值」及「最后一个写入该键的文件路径:行号」，并检查残留备份、旧版 `z` 前缀文件及跨文件/单文件重复键。
- **自动化测试**：新增 `tests/init_sysctl_test.sh` 覆盖单一真源、备份隔离、冲突检测与安全注释/迁出、幂等性、Keepalive 档位、`--check-sysctl` 漂移检出及 `tcpUserTimeout` 风险告警。

## [v1.19.9] - 2026-12-04

### 新增与优化
- **重构 `--xui-policy`（`xui_policy_manager`）**：按物理内存与 CPU 核数自动划分三档（`<=1500MB` 轻量档、`1501–3500MB` 主力档、`>3500MB` 大内存档），并支持 `social`（`auto` 默认）与 `stream`（单人 4K Emby 串流）双模式及 `[menu|auto|social|stream|show|restore]` 全子命令直调。
- **在线备份与统计字段完整保留**：写入 `policy.levels.0` 前使用 SQLite `.backup()` 在线备份（兼容 WAL）并进行完整性/JSON 双重校验，完整保留原有 `statsUserUplink` / `statsUserDownlink` / `statsUserOnline`；重启失败自动停止 `x-ui`、恢复备份并清理 `-wal`/`-shm` 后拉起。
- **`GOMEMLIMIT` 内存对齐与 `--check` 联动检查**：`601–1500MB` 1G 档对齐为 `480MiB`（极速档）/ `450MiB`（高并发档），`1501–3500MB` 保持 `1024MiB`；`--check` 输出新增硬件档位、`GOMEMLIMIT` 与 `policy.levels.0` 展示，并在 `MemTotal <= 3500MB` 且 `bufferSize >= 1024` 时输出高亮 GC 卡顿警告。

## [v1.19.8] - 2026-12-03

### 新增与优化
- **3x-ui Xray 连接策略安全调优（菜单 `4` / `--xui-policy`）**：内置 `tune_xui_policy_menu`，支持自动发现 `x-ui.db`、缺失 `python3` 时自动安装、基于 SQLite `.backup()` 与 `PRAGMA integrity_check` 的全量校验备份（存放在 `/var/lib/vps-init-suite/backups/xui-policy`）；安全下发稳态参数 `handshake=8`、`connIdle=600`、`uplinkOnly=2`、`downlinkOnly=10`（`>=1800MB` 内存同步设置 `bufferSize=1024`），写入或重启 `x-ui` 异常时自动回滚并支持菜单一键恢复。
- **自检第 4 项与入口增强**：`verify_optimization()` 在双栈启用（`IPV6_ENABLED=1`）时同步核验 IPv4 与 IPv6 默认路由 `initcwnd`；新增 `--check` 参数支持直接执行系统状态自检。

## [v1.19.7] - 2026-12-03

### 新增与优化
- **免重启即时激活 `fq` 队列**：`configure_runtime_net_rules()` 在 `FQ_MAXRATE_MBIT=0` 且主网卡尚未切为 `fq` 时也会立即无损切换为 `fq`（兼容 `mq 0:` 多队列自动升级 `handle 1: mq`），运行后即刻生效 BBR + FQ Pacing。
- **Emby 暂停续播保活与窗口释放**：`net.ipv4.tcp_keepalive_time` 缩短为 `90`、`tcp_keepalive_intvl` 为 `10`，避免家用/运营商 NAT 超时断流；极速档启用 `net.ipv4.tcp_adv_win_scale = 2`（高并发档保持 `1`），并在 `IPV6_ENABLED=1` 时同步设置 IPv6 默认路由 `initcwnd` / `initrwnd`。
- **多核单队列网卡 RPS 负载均衡**：对 `2 <= CPU_CORES <= 32` 且仅 `1` 个 `rx-*` 队列的网卡自动写入 `rps_cpus` 掩码与 `rps_flow_cnt = 4096`（配合 `net.core.rps_sock_flow_entries = 32768`），防止高码率 Emby 压爆单核 `CPU0`。
- **严格自检增强**：第 2 项增加 `RPS=已均衡` 状态显示；第 3 项新增 `tcp_keepalive_time == 90` 校验。

## [v1.19.6] - 2026-12-01

### 新增与优化
- **MSS 钳制精准限定外发接口 (`! -o lo`)**：IPv4 TCP MSS 1380 与 IPv6 TCP MSS 1340 规则统一添加 `! -o lo` 排除环回接口，并在运行脚本时自动清理不带 `! -o lo` 的旧规则。
- **防第三方长流卡死 (`tcp_retries2 = 10`)**：写入 `net.ipv4.tcp_retries2 = 10`，防止第三方 Emby 等流媒体连接断流假死，并纳入自检第 3 项严格核验。
- **大内存近程千兆 `tcp_notsent_lowat` 扩容**：当内存 `> 1500MB`、并发档位为 `1` 且 `BW_MBPS >= 1000 && RTT_MS <= 50` 时，将 `tcp_notsent_lowat` 自动提升至 `128KB`（131072）。

## [v1.19.5] - 2026-11-21

### 修复
- **多队列网卡 `mq 0:` 兼容性修复**：修复多核 VPS 网卡默认无显式句柄 `qdisc mq 0: root` 导致子队列（`:1`, `:2`）无法挂载 `fq maxrate` 的问题。自动为 `root` 赋予显式句柄 `handle 1: mq` 并通过 `tc class show` 精准匹配子队列 class id，彻底解决多队列网卡上 `maxrate` 挂载被静默跳过的报错。

## [v1.19.4] - 2026-11-21

### 新增与优化
- **算法升级**：BDP 计算系数从 `1.5×` 提升至 `2.5×` 以抵消 Linux `tcp_adv_win_scale=1` 约 50% 元数据开销，新增 `12MB` / `24MB` 精细窗口阶梯；1G 小内存极速档上限优化为 `12MB` 兼顾速度与防爆。
- **防撞墙软封顶**：新增第 4 参数 `FQ_MAXRATE`（默认 `smart`），对 `≤500M` 跨洋线路自动按 90% 施加 `fq maxrate`，兼容 `mq` 多队列网卡，支持 `off` 干净回退。
- **多图网页与大带宽视频优化**：`initcwnd` 改为按延迟与并发档位自适应（`32 / 20 / 16`）；`tcp_syn_retries` / `tcp_synack_retries` 放宽至 `3`；大内存极速档 `tcp_notsent_lowat` 放宽至 `64KB`。
- **自检与修复**：自检第 2 项新增主网卡 `tc qdisc` 实时 `fq` 与 `maxrate` 校验及未生效重启提醒；修复 `/etc/security/limits.d/99-nofile.conf` 通配符格式问题（修正为 `*`）。

## [v1.19.3] - 2026-11-20

### 新增与优化
- **Google DNS 优选与防 DHCP 抢占**：统一调整 DNS 策略为 `8.8.8.8`（主用）+ `1.1.1.1`（备用），`systemd-resolved` 兜底调整为 `8.8.4.4 1.0.0.1`。新增 `systemd-networkd` `.network.d` 覆盖文件与 `NetworkManager` (`nmcli`) 接口级 DHCP DNS 拦截（不修改原始 Netplan YAML），并在 `/usr/local/sbin/vps-init-runtime.sh` 中追加开机及网卡重载 DNS 自动纠偏。
- **抗晚高峰丢包与首屏加速**：新增 `net.ipv4.tcp_no_metrics_save=1`、`net.ipv4.tcp_frto=2`、`net.ipv4.tcp_reordering=6`、`net.ipv4.tcp_base_mss=1024`，并持久化默认路由 `initcwnd 32 initrwnd 32`；双栈正常机型自动补齐 `ip6tables` TCP MSS 1340 钳制。
- **1GB 极速档余量微调与多队列保护**：1G 单线程极速档微调为 `GOMEMLIMIT=320MiB`、`tcp_mem` 硬顶 280MB，留出更充裕的物理内存缓冲；严格保护多核网卡原生 `mq + fq` 多队列调度不被强制降级覆盖。
- **严格自检升级**：自检报告先触发出站解析再核验 `resolvectl` 当前真实生效的首选与备用 DNS、内核实测缓冲/硬顶及 `x-ui.service` 实际加载的 `OOMScoreAdjust` 与 `GOMEMLIMIT`。

### 修复
- 修复旧版 `sysctl` 碎片按字母序覆盖新参数导致窗口与硬顶打架的问题，统一归档清理并收敛至 `/etc/sysctl.d/99-zzz-vps-init.conf`。
- 修复交互读取偶发超时粘连、`limits.d/99-nofile.conf` 通配符误写以及 `x-ui` drop-in 漏写 `GOMEMLIMIT` / `GOGC` 的问题。
- 优化无 NAT 场景下的内存与 CPU 占用，移除开机强制加载 `nf_conntrack`，仅在内核已启用时按内存分档写入上限。

# iKuai Q3000 · ImmortalWrt MT7981

`build/q3000-agh` 分支仅构建爱快 Q3000，基于 [padavanonly/immortalwrt-mt798x](https://github.com/padavanonly/immortalwrt-mt798x/tree/015af9e3f2ca773392112946abb8c46aa2bbfaa2) 的 `openwrt-21.02`，内核 5.4。保留 MTK 无线驱动，内置 mtwifi-cfg、iStore、AdGuard Home 核心及中文 LuCI。**有线、无线硬件加速默认关闭**。驱动修正已经过主机端逻辑测试，Q3000 实机吞吐待验证。

## 获取固件

打开 [本分支的 Actions](https://github.com/XIAOZHAOXSXH/Build-IK-Q3000-ImmortalWrt-MT798x/actions/workflows/build-q3000.yml?query=branch%3Abuild%2Fq3000-agh)，选择成功的运行，登录 GitHub 后在 **Artifacts** 下载 `iKuai-Q3000-编号-次数`。产物保留 30 天。本分支的工作流只读仓库，不创建或覆盖 Release。手动运行时在 **Run workflow** 中选 `build/q3000-agh`，默认分支有独立的发布流程。

解压后，Linux 可在解压目录运行 `sha256sum -c SHA256SUMS`。Windows PowerShell 可执行 `Get-FileHash -Algorithm SHA256 -Path *.bin`，逐项对照 `SHA256SUMS`。校验不符请停止。

| 文件 | 适用范围 |
| --- | --- |
| `*-squashfs-sysupgrade.bin` | 已运行兼容的 Q3000 固件，当前系统能正确识别本机型并支持 NAND / UBI 升级。先确认 `sysupgrade -T /tmp/实际文件名.bin` 通过，再用 LuCI 升级 |
| `*-squashfs-factory.bin` | 仅限已确认支持此 UBI 镜像格式、且分区布局一致的 U-Boot 恢复环境。请勿直接上传到爱快原厂管理页 |
| `*.manifest`、`build.config` | 固件安装清单与最终编译配置 |
| `AdGuardHome-version.txt`、`sources.txt` | 从镜像提取的核心版本输出和构建源码版本 |

**从旧版迁移前务必核对恢复方式。** 原仓库早期版本的 `platform.sh` 缺少 `ikuai,q3000` 的 NAND 升级分支。新版补丁在启动新版系统后才生效。旧系统拒绝镜像时不要强刷、不要用 `-F`。本机型设备树中的 `ubi` 从 `0x580000` 开始，长度为 `0x4000000`（64 MiB）。刷写前确认设备型号及分区，备份配置和本机校准数据，准备可用恢复路径。跨版本迁移建议不保留旧配置，尤其不要直接恢复旧无线、网络和加速设置。

## 第一次使用

1. 从任一 LAN 口接入电脑，自动获取地址，访问 [192.168.6.1](http://192.168.6.1)。主机名 `XZ-WRT`，主题 Argon。先给 `root` 设置独立的管理密码。
2. 默认的两个无线接口已禁用。分别设置 2.4 GHz 和 5 GHz 的 SSID、加密方式及密码，再启用并保存。
3. 设置 WAN。保持 TurboACC、无线 WHNAT 和设备限速关闭，先用网线确认基础带宽。网页终端和 UPnP 默认不开，Watchcat 需自行添加监测规则。
4. 在「服务 → AdGuard Home」启用预装核心，首次配置从 [192.168.6.1:3000](http://192.168.6.1:3000) 进入。保留 LuCI 和 dnsmasq 使用的端口，可将 AdGuard Home 的管理端口设为 `3000`、DNS 监听设为 `127.0.0.1:5335`。完成向导，确认能解析后，在插件内选「作为 dnsmasq 的上游」。避免把 AdGuard Home 的上游指回本机 dnsmasq。此模式下查询记录可能显示为本机地址。
5. 检查终端能否解析域名、查询日志是否增加。如果 DNS 异常，先取消插件的 DNS 重定向并恢复之前的 dnsmasq 上游设置。

AdGuard Home 使用[官方 Linux ARM64 v1.0.2](https://github.com/AdguardTeam/AdGuardHome/releases/tag/v1.0.2) 的可执行文件，固定 SHA-256，作为 `adguardhome=y` 封装到 `/usr/bin/AdGuardHome/AdGuardHome`，首次使用无需再下载核心。插件提供唯一的启动服务，默认停用，不预先改动 DNS。配置在 `/etc/AdGuardHome.yaml`，工作目录在 `/tmp/AdGuardHome`，重启可能清空统计、日志和本地过滤缓存。请按可用内存控制规则规模。

## 软件与验证

- [基础配置](q3000/q3000.config) 和 [内置包清单](q3000/q3000-overlay.config) 叠加到 MT7981 AX3000 模板，使用 MT7981 的 WARP v2。移除与 mtwifi-cfg 互斥的旧无线前端及配置脚本。
- 包括 DDNS、网络唤醒、Watchcat、UPnP、EQoS MTK、TurboACC MTK、nlbwmon、系统统计、ttyd、自定义命令与对应中文包，以及 htop、nano、tcpdump、curl 和 ca-certificates。预装软件按需启用。硬件限速的效果需结合 HNAT 状态实测，加速流量也可能影响软件统计。
- [加速修正和有线对照测试](docs/hnat.md) 附带[只读检查脚本](tools/q3000-check.sh)。
- [工作流](.github/workflows/build-q3000.yml) 在 [准备阶段](q3000/prepare.sh) 固定源码与 feeds，运行 `make defconfig`、检查内置包和驱动选路。编译后[核验镜像](q3000/verify.sh)，校验设备树、大小、升级元数据和包清单，解包 sysupgrade 的 SquashFS，逐字节比对核心并通过 QEMU 运行 `--version`。构建失败时诊断产物不能用于刷机。

设备适配沿用原仓库的三色 LED、按键和网口定义，参考[恩山无线论坛原帖](https://www.right.com.cn/forum/forum.php?mod=viewthread&tid=8426542)。`lan1`、`lan2`、`lan3` 对应交换机端口 0、1、2，`wan` 对应端口 3。WAN MAC 从 Factory 偏移 `0x10048` 读取，LAN MAC 为其加一。

# Q3000 有线硬件加速复测

这版保留 `kmod-mediatek_hnat`、WARP 和 TurboACC，干净安装后默认走软件转发。主机端能复现 WAN 分类问题。芯片能否正确绑定连接、解决了多少掉速，需要实机对照。交付前没有实测数据时，建议保持关闭。

## 复测方法

找两台有千兆网卡的电脑，各用网线接路由器，关闭电脑的其他网络连接。先做本地 IPv4 路由测试，避免公网测速服务器影响结果。在独立测试网络上，让 WAN 侧服务器与路由器 WAN 在同一子网，例如服务器为 `192.168.50.2/24`，路由器 WAN 为 `192.168.50.1/24`。LAN 侧客户端从 Q3000 获取 `192.168.6.x` 地址。保持 LAN 到 WAN 的正常 NAT。无需向互联网开放测试端口。

1. 在 WAN 侧电脑运行 `iperf3 -s`。仅在测试网络内允许该服务。两侧网口应协商到千兆、全双工。
2. **A 组**保持「网络 → TurboACC」禁用，关闭无线 WHNAT 和设备限速。从 LAN 侧电脑运行下面两条命令，上行和下行各测三遍，记录接收端速率中位数和重传次数。
3. **B 组**只改 TurboACC，选择 MediaTek HNAT 并勾选以太网 HNAT，其他选项保持不变。应用后重新建立连接，重复同样的测试。每次切换建议重启并确认状态，以免沿用之前的流表。
4. **回到 A 组**再测一遍，排除链路波动。若 B 组明显更慢，保持禁用。完成本地测试后恢复原 WAN 配置。如果真实业务使用 PPPoE、运营商 VLAN 或 Wi-Fi，再分别测试对应场景，不要用本地静态 WAN 结果代替。
5. 带宽只有 500 Mbps 的线路可用于确认日常需求。要对比加速前后上限，建议优先看千兆有线测试。

在 LAN 侧电脑启动新连接。第一条是上行，第二条是下行。

```sh
iperf3 -4 -c 192.168.50.2 -P 4 -O 3 -t 30
iperf3 -4 -c 192.168.50.2 -P 4 -O 3 -t 30 -R
```

## 记录状态

从本分支下载源码并解压。在仓库根目录打开另一个终端，分别在空闲、传输中和传输结束时运行[检查脚本](../tools/q3000-check.sh)。脚本通过 SSH 标准输入执行，不写配置，不启停服务，不输出拨号口令、无线密钥或连接列表。若管理地址已改，请替换命令中的地址。

Linux、macOS、Windows 命令提示符可用下列命令。

```sh
ssh root@192.168.6.1 sh < tools/q3000-check.sh
```

Windows PowerShell 可通过命令提示符执行输入重定向。

```powershell
cmd.exe /c "ssh root@192.168.6.1 sh < tools\q3000-check.sh"
```

| 观察项 | 如何判断 |
| --- | --- |
| `mtketh-max-gmac`、`mtkdsa-wan-port` | 新版设备树对应 1 和 3。两个 PPE 和一个 GMAC 是不同指标 |
| `hook_toggle` | A 组期望 `disabled`，B 组期望 `enabled`。模块加载本身不能证明启用 |
| `BIND_PPE0`、`BIND_PPE1` | 默认统计已绑定表项数。比较空闲和传输中的变化，单个计数不能证明某个连接已经卸载，也不能反映实际速率 |
| `qos_toggle`、`eqos.config.enabled`、`WHNAT` | 本轮保持关闭，单独排除限速和无线卸载的影响 |
| `speed`、`duplex`、`rx_errors`、`tx_dropped` | 检查 WAN 和参与测试的 LAN 口，记录每次测试前后的增量。未接线或驱动不提供时可能显示 unknown |

如 `hook_toggle` 为 `unavailable`，检查固件版本、驱动加载及 debugfs 挂载状态。不要将缺少计数器当成数值 0。用路由器本身做 iperf3 服务端无法覆盖 LAN 到 WAN 的转发路径。

## 改动与测试边界

- 原设备树只定义了一个 GMAC，接到 MT7531 的端口 6。HNAT 曾声明两个 GMAC，且缺少 DSA WAN 端口。本分支将数量设为 1，指定 WAN 为交换机端口 3。
- 在锁定的驱动中，`IS_LAN()` 和 `IS_WAN()` 都会匹配名为 `wan` 的接口。按原顺序，`hnat_set_iif()` 先进入 LAN 分支。现在对明确配置了 DSA WAN 的设备优先识别 WAN。
- 原双 GMAC 路径选 `hw_path.dev`。如果只改成单 GMAC，原代码就会转选 `virt_dev`，可能是 `pppoe-wan` 或 `wan.35`。本分支在 DSA 模式下继续使用下层端口，保留 VLAN 和 PPPoE 信息。
- 修正 `mtkhqos` 匿名配置段导致启动时取默认值的问题。S19 的 `mtkhqos` 和 S90 的 TurboACC 都按关闭处理，两个频段的 DAT 和无线生成配置也默认关闭 WHNAT。

在已执行 `bash q3000/prepare.sh` 的构建环境内，从仓库根目录运行 `python3 tests/hnat_paths.py openwrt` 即可复现分支判断。该测试提取打补丁前后的驱动判断逻辑，在主机上用模拟结构运行，覆盖 3 个 LAN 口、WAN、普通出站、PPPoE、802.1Q 和 PPPoE over VLAN。解析后的接口作为输入，内核回调、PPE 和物理链路不在模拟范围内。

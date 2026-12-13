#!/bin/sh
# Read-only snapshot for a wired A/B test. No config dumps, flow tuples or IPs.
export LC_ALL=C
board="$(cat /tmp/sysinfo/board_name 2>/dev/null)"
if [ "$board" != 'ikuai,q3000' ]; then
    echo 'Expected a running Q3000 with board name ikuai,q3000.' >&2
    exit 1
fi
printf 'board=%s kernel=%s\n' "$board" "$(uname -r)"
for key in network.wan.proto turboacc.config.fastpath \
    turboacc.config.fastpath_mh_eth_hnat turboacc.config.fastpath_mh_eth_hnat_v6 \
    'mtkhqos.@global[0].hnat' 'mtkhqos.@global[0].hqos' eqos.config.enabled \
    AdGuardHome.AdGuardHome.enabled; do
    value=$(uci -q get "$key") || value=unset
    printf '%s=%s\n' "$key" "$value"
done
for dat in /etc/wireless/mediatek/mt7981.dbdc.b[01].dat; do
    [ -r "$dat" ] || continue
    printf '%s %s\n' "${dat##*/}" "$(grep '^WHNAT=' "$dat")"
done
for key in mtketh-max-gmac mtkdsa-wan-port; do
    node="/proc/device-tree/hnat@15000000/$key"
    if [ -r "$node" ] && command -v hexdump >/dev/null; then
        printf '%s=0x%s\n' "$key" "$(hexdump -ve '1/1 "%02x"' "$node")"
    fi
done
dmesg 2>/dev/null | grep -E 'gmac num = [0-9]|wan dsa port = [0-9]'
for key in hook_toggle qos_toggle hnat_stats; do
    node="/sys/kernel/debug/hnat/$key"
    printf '%s ' "$key"
    if [ -r "$node" ]; then
        cat "$node"
    else
        echo unavailable
    fi
done
for port in wan lan1 lan2 lan3 eth0; do
    dir="/sys/class/net/$port"
    [ -d "$dir" ] || continue
    printf '%s' "$port"
    for key in carrier speed duplex statistics/rx_errors statistics/tx_errors \
        statistics/rx_dropped statistics/tx_dropped; do
        value=$(cat "$dir/$key" 2>/dev/null) || value=unknown
        printf ' %s=%s' "${key##*/}" "$value"
    done
    printf '\n'
done
awk '/^(MemTotal|MemAvailable):/ {print}' /proc/meminfo
df -h /overlay 2>/dev/null
core=/usr/bin/AdGuardHome/AdGuardHome
if [ -x "$core" ]; then
    "$core" --version
else
    echo 'AdGuard Home core missing'
fi

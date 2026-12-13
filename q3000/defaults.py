"""Fresh-install policy for this image only. Run after cloning the feeds."""
from pathlib import Path


def replace(file, before, after):
    path = Path(file)
    data = path.read_text()
    if data.count(before) != 1:
        raise SystemExit(f"Unexpected source in {file}: {before!r}")
    path.write_text(data.replace(before, after))


# mtkhqos (S19) and TurboACC (S90) both write hook_toggle. Patch the
# package defaults themselves: an earlier 99-* uci-defaults file loses
# to the unnumbered turboacc script on first boot.
mtk = "package/mtk/applications/"
replace(mtk + "mtkhqos_util/files/mtkhqos.config", "option hnat 1", "option hnat 0")
turbo = mtk + "luci-app-turboacc-mtk/root/etc/uci-defaults/turboacc"
replace(turbo, '"turboacc.config.fastpath"="mediatek_hnat"',
        '"turboacc.config.fastpath"="disabled"')
for field in ("fastpath_mh_eth_hnat", "fastpath_mh_eth_hnat_v6"):
    replace(turbo, f'"turboacc.config.{field}"="1"', f'"turboacc.config.{field}"="0"')
replace(turbo, 'uci -q commit "turboacc"',
        'uci -q set "turboacc.global.set"="1"\nuci -q commit "turboacc"')

# Keep the driver and WARP available. Set WHNAT before the driver first
# reads the DAT files and when netifd generates the two radios.
for band in (0, 1):
    replace(f"package/mtk/drivers/wifi-profile/files/mt7981/mt7981.dbdc.b{band}.dat",
            "WHNAT=1", "WHNAT=0")
wifi = mtk + "mtwifi-cfg/files/mtwifi.sh"
replace(wifi, "set wireless.${dev}.serialize=1",
        "set wireless.${dev}.serialize=1\n\t\t\t\t\tset wireless.${dev}.whnat=0")
# No shared password and no open access point during provisioning.
replace(wifi, "set wireless.default_${dev}.encryption=none",
        "set wireless.default_${dev}.encryption=none\n\t\t\t\t\tset wireless.default_${dev}.disabled=1")

# Do not start a web shell or reboot on six hours of missed public pings.
replace("feeds/packages/utils/ttyd/files/ttyd.config", "config ttyd\n",
        "config ttyd\n\toption enable '0'\n")
Path("feeds/packages/utils/watchcat/files/watchcat.config").write_text(
    "# Add a monitoring rule in LuCI to enable Watchcat.\n")

# Keep the YAML, never back up a second copy of a 30+ MiB executable.
agh = "package/luci-app-adguardhome/root/etc/config/AdGuardHome"
replace(agh, "option workdir '/usr/bin/AdGuardHome'", "option workdir '/tmp/AdGuardHome'")
replace(agh, "\tlist upprotect '$binpath'\n", "")

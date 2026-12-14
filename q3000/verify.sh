#!/usr/bin/env bash
# Run from the patch repository root after make succeeds.
set -euo pipefail
export LC_ALL=C
here="$PWD/q3000"
dist="$PWD/dist"
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
cd openwrt
python3 "$here/configure.py" check
out=bin/targets/mediatek/mt7981
shopt -s nullglob
factory=("$out"/*-ikuai_q3000-squashfs-factory.bin)
upgrade=("$out"/*-ikuai_q3000-squashfs-sysupgrade.bin)
manifest=("$out"/*.manifest)
dtb=(build_dir/target-*/linux-mediatek_mt7981/image-mt7981-ikuai-q3000.dtb)
for group in factory upgrade manifest dtb; do
    declare -n files="$group"
    if (( ${#files[@]} != 1 )) || [[ ! -s "${files[0]}" ]]; then
        echo "Expected exactly one non-empty $group output" >&2
        exit 1
    fi
done
test "$(fdtget "$dtb" /hnat@15000000 mtketh-max-gmac)" = 1
test "$(fdtget -t s "$dtb" /hnat@15000000 mtketh-wan)" = wan
test "$(fdtget "$dtb" /hnat@15000000 mtkdsa-wan-port)" = 3
test "$(fdtget -t x "$dtb" /nmbm_spim_nand/partitions/partition@580000 reg)" = '580000 4000000'
for bin in "$factory" "$upgrade"; do
    (( $(stat -c %s "$bin") < 64 * 1024 * 1024 ))
done
test "$(head -c4 "$factory")" = 'UBI#'
staging_dir/host/bin/fwtool -i "$scratch/metadata.json" "$upgrade"
python3 -c 'import json, sys
if "ikuai,q3000" not in json.load(open(sys.argv[1]))["supported_devices"]:
    sys.exit("Device missing from sysupgrade metadata")' "$scratch/metadata.json"
tar -xOf "$upgrade" sysupgrade-ikuai_q3000/root > "$scratch/root.squashfs"
# Inspect the shipped files without trying to recreate /dev/console as root.
unsquashfs -no-progress -d "$scratch/fs" "$scratch/root.squashfs" \
    etc lib/upgrade/platform.sh lib/functions.sh lib/wifi/mtwifi.sh \
    sbin/mtwifi_cfg usr/bin/AdGuardHome www/luci-static/istore/index.js
root="$scratch/fs"
sh "$here/test-upgrade.sh" "$root/lib/upgrade/platform.sh" "$upgrade" "$factory"
python3 "$here/configure.py" manifest "$manifest"
test -x "$root/etc/init.d/AdGuardHome"
test ! -e "$root/etc/init.d/adguardhome"
grep -Fq "option binpath '/usr/bin/AdGuardHome/AdGuardHome'" "$root/etc/config/AdGuardHome"
core="$root/usr/bin/AdGuardHome/AdGuardHome"
test -x "$core"
readelf -h "$core" | grep 'Machine:.*AArch64'
archive=(dl/adguardhome-*-linux-arm64.tar.gz)
test "${#archive[@]}" -eq 1
hash=$(sed -n 's/^PKG_HASH:=//p' "$here/adguardhome.mk")
echo "$hash  $archive" | sha256sum -c -
tar -xzf "$archive" -C "$scratch"
cmp "$scratch/AdGuardHome/AdGuardHome" "$core"
timeout 60s qemu-aarch64 "$core" --version 2>&1 | tee "$scratch/AdGuardHome-version.txt"
grep -Fq "v$(sed -n 's/^PKG_VERSION:=//p' "$here/adguardhome.mk")" "$scratch/AdGuardHome-version.txt"
grep -Fq '"turboacc.config.fastpath"="disabled"' "$root/etc/uci-defaults/turboacc"
# Exercise config_get with the same section name and fallback as /sbin/mtkhqos.
# Read only the packaged UCI defaults, with no router or debugfs writes.
bash -c '
    IPKG_INSTROOT="$1"
    . "$1/lib/functions.sh"
    . "$1/etc/config/mtkhqos" || exit 1
    config_get hnat global hnat 1
    test "$hnat" = 0
' check-mtkhqos "$root"
grep -Fq 'set wireless.default_${dev}.disabled=1' "$root/lib/wifi/mtwifi.sh"
grep -Fq "option enable '0'" "$root/etc/config/ttyd"
for dat in "$root"/etc/wireless/mediatek/mt7981.dbdc.b{0,1}.dat; do
    grep -Fxq 'WHNAT=0' "$dat"
done
test -x "$root/sbin/mtwifi_cfg"
grep -Fq 'set wireless.${dev}.whnat=0' "$root/lib/wifi/mtwifi.sh"
test -s "$root/www/luci-static/istore/index.js"
istore_id=$(staging_dir/host/bin/usign -F -p "$here/istore-usign.pub")
test "$istore_id" = a56f16274c6d486b
cmp "$here/istore-usign.pub" "$root/etc/opkg/keys/$istore_id"
mkdir -p "$dist"
cp "$factory" "$upgrade" "$manifest" "$scratch/AdGuardHome-version.txt" "$dist/"
cp .config "$dist/build.config"
{
    for path in .. . feeds/packages feeds/luci package/luci-app-adguardhome; do
        printf '%s  %s\n' "$(git -C "$path" rev-parse HEAD)" "$path"
    done
} > "$dist/sources.txt"
cd "$dist"
sha256sum *.bin *.manifest *.txt build.config > SHA256SUMS
sha256sum -c SHA256SUMS
grep -F '.bin' SHA256SUMS

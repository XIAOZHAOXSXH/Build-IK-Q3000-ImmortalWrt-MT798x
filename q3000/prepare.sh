#!/usr/bin/env bash
# Run from the patch repository root, with no existing openwrt/ checkout.
set -euo pipefail
src="$PWD/q3000"
checkout() {
    local url="$1" rev="$2" dest="$3"
    if [[ -e "$dest" ]]; then echo "Already exists: $dest" >&2; exit 1; fi
    git init -q "$dest"
    git -C "$dest" remote add origin "https://github.com/$url.git"
    git -C "$dest" fetch --depth 1 origin "$rev"
    git -C "$dest" checkout -q --detach FETCH_HEAD
    test "$(git -C "$dest" rev-parse HEAD)" = "$rev"
}

checkout padavanonly/immortalwrt-mt798x 015af9e3f2ca773392112946abb8c46aa2bbfaa2 openwrt
cd openwrt
checkout immortalwrt/packages e09f3c7d1903cfe7f523e209ab3ec778013ba309 feeds/packages
checkout immortalwrt/luci 5829eabba50ec0afa17d2ee486bc90dc15180c34 feeds/luci
checkout stevenjoezhang/luci-app-adguardhome 27d7beecc308f02c6d6f0a9c68420f531c9268d4 package/luci-app-adguardhome
# The vendored iStore source is missing src/key-build.pub (ignored by
# key-build*). Restore the feed public key from linkease/istore at
# 4c5098f1af6c991dca194990a895abdda5cd9490, matching both package Makefiles.
istore=package/istore/luci-app-store/luci/luci-app-store
test -f "$istore/src/Makefile"
install -m 0644 "$src/istore-usign.pub" "$istore/src/key-build.pub"
echo "1d1722a67025a160806e52a53ba630f249ea8c32a9c6031298d0445663cde4fa  $istore/src/key-build.pub" | sha256sum -c -

# All selected feed packages are supplied by packages and luci.
grep -E '^src-git-full (packages|luci) ' feeds.conf.default > feeds.conf
cp "$src/adguardhome.mk" feeds/packages/net/adguardhome/Makefile
python3 "$src/patch_q3000.py"
python3 "$src/defaults.py"
./scripts/feeds update -i -a
./scripts/feeds install -a
python3 "$src/configure.py" prepare
make defconfig
python3 "$src/configure.py" check

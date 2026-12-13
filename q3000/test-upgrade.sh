#!/bin/sh
# Exercise only the installed image validator and the upgrade dispatcher.
# No MTD/UBI helpers are loaded. The two dispatch targets are test doubles.
set -eu
board_name() { echo 'ikuai,q3000'; }
get_magic_long() { od -An -N4 -tx1 "$1" | tr -d ' \n'; }
. "$1"
nand_do_upgrade() { echo "NAND $1"; }
default_do_upgrade() { echo "RAW $1"; }
platform_check_image "$2"
if platform_check_image "$3"; then
    echo "Unexpected acceptance of a non-Q3000 sysupgrade tar" >&2
    exit 1
fi
test "$(platform_do_upgrade "$2")" = "NAND $2"
echo "Q3000 sysupgrade check and NAND dispatch passed"

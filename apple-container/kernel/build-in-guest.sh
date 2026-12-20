#!/bin/bash
# Runs inside a throwaway Debian container booted on `container`'s default
# kernel (see ../kernel.sh). FortiClient's iked needs PF_KEY (CONFIG_NET_KEY),
# which the default Kata kernel leaves out. If this kernel has it, write
# "default" to /out/result and stop. Otherwise rebuild the same upstream
# version from kernel.org with this kernel's own config (/proc/config.gz), plus
# PF_KEY and minus debug info, and write the image's file name to /out/result.
set -euo pipefail

if [ -e /proc/net/pfkey ]; then
    echo "the default kernel already has PF_KEY: no custom kernel needed"
    echo default >/out/result
    exit 0
fi
[ -e /proc/config.gz ] || { echo "no /proc/config.gz: can't copy this kernel's config" >&2; exit 1; }

# 6.18.56 -> 6.18.56; 6.19.0 -> 6.19 (kernel.org drops a .0 patch level).
kver=$(uname -r | grep -oE '^[0-9]+\.[0-9]+(\.[0-9]+)?')
case $kver in *.*.0) kver=${kver%.0} ;; esac
major=${kver%%.*}
out=vmlinux-$kver-pfkey

echo "building $out from kernel.org ($(nproc) CPUs)"
apt-get update -qq
apt-get install -y -qq --no-install-recommends \
    build-essential bc bison flex libssl-dev libelf-dev xz-utils curl ca-certificates python3 cpio >/dev/null

mkdir -p /build && cd /build
base=https://cdn.kernel.org/pub/linux/kernel/v$major.x
curl -fsSLO "$base/linux-$kver.tar.xz"
curl -fsSL "$base/sha256sums.asc" | grep " linux-$kver.tar.xz\$" | sha256sum -c -
tar xf "linux-$kver.tar.xz"
cd "linux-$kver"

zcat /proc/config.gz >.config
./scripts/config --enable NET_KEY \
    --disable DEBUG_INFO --enable DEBUG_INFO_NONE \
    --disable DEBUG_INFO_DWARF_TOOLCHAIN_DEFAULT --disable DEBUG_INFO_BTF
make -s olddefconfig
grep -qx CONFIG_NET_KEY=y .config || { echo "CONFIG_NET_KEY didn't stick" >&2; exit 1; }

make -s -j"$(nproc)" Image
cp arch/arm64/boot/Image "/out/$out"
cp .config "/out/$out.config"
echo "$out" >/out/result
echo "built $out"

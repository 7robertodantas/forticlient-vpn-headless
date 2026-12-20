#!/usr/bin/env bash
# Print the kernel the gateway should boot with Apple's `container`: the path
# of a cached kernel with PF_KEY, or nothing when the default kernel has PF_KEY.
#
#   apple-container/kernel.sh [--rebuild]
#
# The first run boots a throwaway build container on the default kernel and,
# if that kernel lacks PF_KEY, builds the same version with it (a few minutes,
# once). The result is cached in ~/.local/share/fcvpn/kernels/ ($FCVPN_DATA_DIR)
# and reused until --rebuild (`fcvpn kernel`). Progress goes to stderr.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
KDIR=${FCVPN_DATA_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/fcvpn}/kernels
CURRENT=$KDIR/current   # holds "default" or the cached kernel's file name

use() {
    local name
    name=$(cat "$CURRENT")
    if [ "$name" = default ]; then return 0; fi
    [ -f "$KDIR/$name" ] || { echo "fcvpn: $KDIR/$name is missing" >&2; return 1; }
    echo "$KDIR/$name"
}

if [ "${1:-}" != --rebuild ] && [ -f "$CURRENT" ] && use; then exit 0; fi

mkdir -p "$KDIR"
rm -f "$KDIR/result"
echo "==> checking the default kernel for PF_KEY; building one with it if needed (once, a few minutes)" >&2
container run --rm --name fct-kernel-build \
    -c "$(sysctl -n hw.ncpu)" -m 8G \
    -v "$KDIR:/out" -v "$here/kernel:/scripts:ro" \
    debian:trixie-slim bash /scripts/build-in-guest.sh >&2
[ -s "$KDIR/result" ] || { echo "fcvpn: the kernel build failed" >&2; exit 1; }
mv "$KDIR/result" "$CURRENT"
use

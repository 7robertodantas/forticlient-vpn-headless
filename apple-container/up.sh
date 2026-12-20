#!/usr/bin/env bash
# Start the gateway with Apple's `container` (macOS 26+, Apple Silicon): the
# Docker image, in its own lightweight VM, booted on a kernel with PF_KEY.
# Run by `fcvpn up` (gateway = container). Environment:
#   FCVPN_PROFILES  directory of FortiClient XML exports, mounted read-only
#   FCVPN_SOCKS     host:port where SOCKS5 is published (127.0.0.1:1080)
#   FCVPN_SUBNET    optional private subnet for the gateway's network; the
#                   default network is 192.168.64.0/24, which must not overlap
#                   a subnet the VPN pushes
#   FCVPN_MEMORY    VM memory (512M)
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$here/.." && pwd)
NAME=fct-headless
IMAGE=fct-headless
PROFILES=${FCVPN_PROFILES:?}
SOCKS=${FCVPN_SOCKS:-127.0.0.1:1080}

say() { echo "==> $*" >&2; }

command -v container >/dev/null ||
    { echo "fcvpn: Apple's container CLI isn't installed (brew install container)" >&2; exit 1; }
if ! container system status >/dev/null 2>&1; then
    say "starting container services"
    container system start --enable-kernel-install
fi

kernel=$("$here/kernel.sh")

if ! container image inspect "$IMAGE" >/dev/null 2>&1; then
    say "building the $IMAGE image"
    container build -f "$ROOT/docker/Dockerfile" -t "$IMAGE" "$ROOT"
    # The builder is a 2 GB VM of its own; don't leave it running.
    container builder stop >/dev/null 2>&1 || true
fi

net=()
if [ -n "${FCVPN_SUBNET:-}" ]; then
    container network inspect "$NAME" >/dev/null 2>&1 ||
        container network create --subnet "$FCVPN_SUBNET" "$NAME" >/dev/null
    net=(--network "$NAME")
fi

container delete --force "$NAME" >/dev/null 2>&1 || true
mkdir -p "$PROFILES"
say "starting $NAME${kernel:+ on $(basename "$kernel")}"
container run -d --name "$NAME" --init \
    ${kernel:+--kernel "$kernel"} \
    --cap-add NET_ADMIN --cap-add SYS_PTRACE --cap-add SYS_ADMIN \
    -m "${FCVPN_MEMORY:-512M}" \
    ${net[@]+"${net[@]}"} \
    -v "$PROFILES:/profiles:ro" \
    -p "$SOCKS:1080" \
    "$IMAGE" >/dev/null

for _ in $(seq 1 60); do
    container logs "$NAME" 2>&1 | grep -q 'Ready\.' && break
    sleep 1
done
container logs "$NAME" 2>&1 | tail -n 20

#!/usr/bin/env bash
set -euo pipefail

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)
archive="$root/tools/s10-workspace/packages/s10-toolchain-jazzy-arm64-v1.tar.gz"
destination="$root/toolchain/jazzy-arm64-v1"
if [[ $(uname -m) != aarch64 || ${ROS_DISTRO:-} != jazzy || ! -f $archive ]]; then
    exit 0
fi

if [[ ! -f $destination/.ready ]]; then
    mkdir -p -- "$root/toolchain"
    exec 9>"$root/toolchain/.s10-unpack.lock"
    flock -x 9
    if [[ ! -f $destination/.ready ]]; then
        staging=$(mktemp -d "$root/toolchain/.s10-unpack.XXXXXXXX")
        trap 'rm -rf -- "$staging"' EXIT
        tar -xmf "$archive" -C "$staging"
        test -x "$staging/bin/ninja"
        test -x "$staging/bin/ninja-standard"
        test -x "$staging/ld.lld"
        test -r "$staging/libjemalloc.so.2"
        test -r "$staging/prefix/share/rosidlcpp_generator_c/s10-jazzy-source-v1"
        touch "$staging/.ready"
        mv -T -- "$staging" "$destination"
    fi
fi
printf '%s\n' "$destination"

#!/usr/bin/env bash
# Native S10 build on the four big cores of an RK3588.
set -eo pipefail

repo=${S10_SDK_ROOT:-$(cd -- "$(dirname -- "$0")/.." && pwd -P)}
out=${1:-"$HOME/s10-big-cores-ninja4"}
if (( $# )); then shift; fi
source "${S10_ROS_SETUP:-/opt/ros/jazzy/setup.bash}"
if ! command -v ninja >/dev/null && [[ -x "$HOME/.local/opt/s10-build-tools/bin/ninja" ]]; then
    export PATH="$HOME/.local/opt/s10-build-tools/bin:$PATH"
fi
export CMAKE_GENERATOR=Ninja MAKEFLAGS=-j4 CMAKE_BUILD_PARALLEL_LEVEL=4 CCACHE_DISABLE=1
mkdir -p -- "$out"
out=$(cd -- "$out" && pwd -P)
s10_entry=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
unset S10_OVERLAP_ACTIVE S10_DRDDS_BUILD_PACKAGE S10_PARENT_BIG4_MASK
cd -- "$repo"
repo=$PWD
# Select a jobserver-capable Ninja explicitly. Cache its real path for standalone cmake --build.
if [[ -n ${S10_OVERLAP_NINJA:-} ]]; then
    source "$s10_entry/s10-parallel/setup.bash"
    s10_select_ninja "$@"
    set -- "$@" "-DCMAKE_MAKE_PROGRAM=$out/.s10-ninja/ninja"
fi
cmd=(taskset -c 4,5,6,7 colcon --log-base "$out/log" build --executor sequential
     --base-paths src/drdds src/S10_sdk_deploy --packages-up-to s10_sdk_deploy
     --build-base "$out/build" --install-base "$out/install" --event-handlers desktop_notification-
     --cmake-args -DBUILD_PLATFORM=arm "$@")
TIMEFORMAT='Wall %3R s | User %3U s | System %3S s'
build_packages() (
    if [[ ${S10_EARLY_GAMEPAD:-0} != 1 ]]; then exec "${cmd[@]}"; fi
    export S10_EARLY_GAMEPAD_DIR="$out/.s10-gamepad"
    mkdir -p "$S10_EARLY_GAMEPAD_DIR"
    taskset -c 5 bash "$s10_entry/s10-parallel/gamepad.bash" \
        "$repo/src/S10_sdk_deploy" "$S10_EARLY_GAMEPAD_DIR" \
        -DCMAKE_CXX_COMPILER=aarch64-linux-gnu-g++ "$@" > "$S10_EARLY_GAMEPAD_DIR/early.log" 2>&1 &
    local prepare=$! rc=0
    "${cmd[@]}" || rc=$?
    if ! wait "$prepare"; then
        cat "$S10_EARLY_GAMEPAD_DIR/early.log" >&2
        return 1
    fi
    return "$rc"
)
{
    printf 'Source %s\nOutput %s\n' "$repo" "$out"
    printf 'ROS %s | Ninja %s | CMAKE_BUILD_PARALLEL_LEVEL=%s | CCACHE_DISABLE=%s\n' \
        "$ROS_DISTRO" "$(ninja --version)" "$CMAKE_BUILD_PARALLEL_LEVEL" "$CCACHE_DISABLE"
    taskset -c 4,5,6,7 awk '/^Cpus_allowed_list:/ {print}' /proc/self/status
    printf 'Command'; printf ' %q' "${cmd[@]}"; printf '\n'
    time build_packages "$@"
} 2>&1 | tee "$(mktemp "$out/console.XXXXXX.log")"

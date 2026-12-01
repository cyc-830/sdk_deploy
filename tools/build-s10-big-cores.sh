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
cd -- "$repo"
cmd=(taskset -c 4,5,6,7 colcon --log-base "$out/log" build --executor sequential
     --base-paths src/drdds src/S10_sdk_deploy --packages-up-to s10_sdk_deploy
     --build-base "$out/build" --install-base "$out/install" --event-handlers desktop_notification-
     --cmake-args -DBUILD_PLATFORM=arm "$@")
TIMEFORMAT='Wall %3R s | User %3U s | System %3S s'
{
    printf 'Source %s\nOutput %s\n' "$repo" "$out"
    printf 'ROS %s | Ninja %s | CMAKE_BUILD_PARALLEL_LEVEL=%s | CCACHE_DISABLE=%s\n' \
        "$ROS_DISTRO" "$(ninja --version)" "$CMAKE_BUILD_PARALLEL_LEVEL" "$CCACHE_DISABLE"
    taskset -c 4,5,6,7 awk '/^Cpus_allowed_list:/ {print}' /proc/self/status
    printf 'Command'; printf ' %q' "${cmd[@]}"; printf '\n'
    time "${cmd[@]}"
} 2>&1 | tee "$(mktemp "$out/console.XXXXXX.log")"

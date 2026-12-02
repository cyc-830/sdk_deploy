#!/usr/bin/env bash
# Build the two native S10 packages in one Ninja graph, then run each package's install recipe.
set -eo pipefail
if (( $# < 1 )); then
    echo "Usage: $0 OUTPUT [CMake -D options ...]" >&2
    exit 2
fi
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
out=$(realpath -m -- "$1")
shift
if [[ $out == / || $out == "$root" || $out == "$root/src" || $out == "$root"/src/* ]]; then
    echo 'Choose a separate build output directory' >&2
    exit 2
fi
# A capability-bearing taskset can drop TMPDIR. GCC also accepts TMP and TEMP.
export TMPDIR="${TMPDIR:-${TMP:-$out/tmp}}"
mkdir -p -- "$TMPDIR"
export TMP="$TMPDIR" TEMP="$TMPDIR"
# Affinity includes the install and configuration tools, as well as native compilation.
if [[ $(awk '/^Cpus_allowed_list:/{print $2}' /proc/self/status) != 4-7 ]]; then
    if [[ ${S10_CHECKED_WORKSPACE_AFFINITY:-0} == 1 ]]; then
        echo "This process cannot use all four cores 4,5,6,7" >&2
        exit 2
    fi
    export S10_CHECKED_WORKSPACE_AFFINITY=1
    exec taskset -c 4,5,6,7 bash "$root/tools/build-s10-workspace.sh" "$out" "$@"
fi
source "${S10_ROS_SETUP:-/opt/ros/jazzy/setup.bash}"
ninja=$(command -v -- "${S10_WORKSPACE_NINJA:-ninja}")
ninja=$(realpath -e -- "$ninja")
export CMAKE_GENERATOR=Ninja MAKEFLAGS=-j4 CMAKE_BUILD_PARALLEL_LEVEL=4 CCACHE_DISABLE=1
unset S10_OVERLAP_ACTIVE S10_DRDDS_BUILD_PACKAGE S10_PARENT_BIG4_MASK
export S10_EARLY_GAMEPAD_DIR="$out/gamepad-build"
for argument; do
    case $argument in
        -DCMAKE_MAKE_PROGRAM[:=]*|-DBUILD_PLATFORM[:=]*|-DSDK_OUTPUT[:=]*|-DSDK_SOURCE[:=]*|-DS10_GAMEPAD_ONLY[:=]*|-DS10_EARLY_GAMEPAD_DIR[:=]*)
            echo "The workspace entry supplies this setting: $argument" >&2; exit 2 ;;
        -D*) ;;
        *) echo "Expected a -D CMake option, got $argument" >&2; exit 2 ;;
    esac
done
mkdir -p -- "$out"
exec 9>"$out/.s10-workspace.lock"
flock -x 9
if [[ -f $out/build/CMakeCache.txt ]] &&
    ! grep -Fxq "CMAKE_HOME_DIRECTORY:INTERNAL=$root/tools/s10-workspace" "$out/build/CMakeCache.txt"; then
    echo "A different CMake project already owns $out/build" >&2
    exit 2
fi
touch "$out/COLCON_IGNORE"
args=("-DCMAKE_MAKE_PROGRAM=$ninja" -DBUILD_PLATFORM=arm)
taskset -c 5 bash "$root/tools/s10-parallel/gamepad.bash" \
    "$root/src/S10_sdk_deploy" "$S10_EARLY_GAMEPAD_DIR" "${args[@]}" \
    -DCMAKE_CXX_COMPILER=aarch64-linux-gnu-g++ -DCMAKE_BUILD_TYPE=Release "$@" > "$out/early.log" 2>&1 &
early=$!
status=0
env S10_PARENT_BIG4_MASK=4-7 taskset -c 4,6,7 cmake -S "$root/tools/s10-workspace" \
    -B "$out/build" -G Ninja "${args[@]}" "-DSDK_SOURCE=$root" "-DSDK_OUTPUT=$out" "$@" || status=$?
if ! wait "$early"; then
    cat "$out/early.log" >&2
    exit 1
fi
if (( status )); then exit "$status"; fi
# Stock Ninja accepts edge variables. The optional scheduler uses them on the first cold build.
perl "$root/tools/s10-workspace/cold-costs.pl" "$out/build/build.ninja"
cmake --build "$out/build" --parallel 4
# colcon supplies its normal package discovery, prefix and setup scripts.
colcon --log-base "$out/log" build --executor sequential \
    --base-paths "$out/colcon-src/drdds" "$out/colcon-src/s10_sdk_deploy" \
    --packages-up-to s10_sdk_deploy --build-base "$out/colcon-build" --install-base "$out/install" \
    --event-handlers desktop_notification- --cmake-args "-DCMAKE_MAKE_PROGRAM=$ninja"

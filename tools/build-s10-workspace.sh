#!/usr/bin/env bash
# Build the two native S10 packages in one Ninja graph, then run each package's install recipe.
set -eo pipefail

usage() {
    printf 'Usage: %s [--packages-up-to s10_sdk_deploy] [--cmake-args CMAKE_OPTIONS...]\n' "$0"
    printf '       %s OUTPUT [CMAKE_OPTIONS...]\n' "$0"
}

fail() {
    printf '%s\n' "$1" >&2
    exit 2
}

original_args=("$@")
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
out="$root/build/s10-workspace"
explicit_output=false
if [[ $# -gt 0 && $1 != -* ]]; then
    out=$1
    explicit_output=true
    shift
fi
while (( $# )); do
    case $1 in
        -h|--help)
            usage
            exit 0
            ;;
        --packages-up-to)
            [[ ${2:-} == s10_sdk_deploy ]] || fail '--packages-up-to expects s10_sdk_deploy'
            shift 2
            ;;
        --cmake-args)
            shift
            break
            ;;
        *)
            [[ $explicit_output == true ]] || fail "Unknown workspace argument '$1'. Put CMake options after --cmake-args."
            break
            ;;
    esac
done

cmake_options=()
ninja_choice=${S10_WORKSPACE_NINJA:-}
while (( $# )); do
    argument=$1
    shift
    case $argument in
        -D|-G)
            (( $# )) || fail "$argument requires a value"
            argument+=$1
            shift
            ;;
        -C|-U|--toolchain)
            (( $# )) || fail "$argument requires a value"
            cmake_options+=("$argument" "$1")
            shift
            continue
            ;;
    esac
    case $argument in
        -D*)
            setting=${argument#-D}
            value=${setting#*=}
            case ${setting%%[:=]*} in
                BUILD_PLATFORM)
                    [[ $value == arm ]] || fail 'The native S10 workspace requires -DBUILD_PLATFORM=arm'
                    continue
                    ;;
                CMAKE_MAKE_PROGRAM)
                    ninja_choice=$value
                    continue
                    ;;
                CMAKE_GENERATOR)
                    [[ $value == Ninja ]] || fail 'The native S10 workspace requires Ninja'
                    continue
                    ;;
                CMAKE_INSTALL_PREFIX|SDK_SOURCE|SDK_OUTPUT|S10_GAMEPAD_ONLY|S10_EARLY_GAMEPAD_DIR)
                    fail "The workspace manages ${setting%%[:=]*}. Pass OUTPUT to change its output directory."
                    ;;
            esac
            ;;
        -GNinja)
            continue
            ;;
        -G*|-S*|-B*|-H*|-P*|--preset*|--build*|--install*|--workflow*|--open|--find-package)
            fail "The workspace manages the Ninja configure, build and install steps: $argument"
            ;;
    esac
    cmake_options+=("$argument")
done

out=$(realpath -m -- "$out")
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
    exec taskset -c 4,5,6,7 bash "$root/tools/build-s10-workspace.sh" "${original_args[@]}"
fi
source "${S10_ROS_SETUP:-/opt/ros/jazzy/setup.bash}"

# A prepared toolchain beside the checkout is used by the board deployment.
# Explicit output invocations keep their existing environment and defaults.
profile_args=()
toolchain_dir=${S10_WORKSPACE_TOOLCHAIN:-}
if [[ -z $toolchain_dir && $explicit_output == false ]]; then
    for candidate in "$root/toolchain" "$root/../toolchain"; do
        if [[ -f $candidate/prefix/share/rosidlcpp_generator_c/s10-jazzy-source-v1 ]]; then
            toolchain_dir=$candidate
            break
        fi
    done
    if [[ -z $toolchain_dir ]]; then
        toolchain_dir=$(bash "$root/tools/s10-workspace/unpack-toolchain.sh")
    fi
fi
if [[ -n $toolchain_dir ]]; then
    toolchain_dir=$(realpath -e -- "$toolchain_dir") || fail "Cannot find S10 toolchain: $toolchain_dir"
    if [[ ! -x $toolchain_dir/bin/ninja || ! -x $toolchain_dir/ld.lld ||
          ! -r $toolchain_dir/libjemalloc.so.2 ||
          ! -f $toolchain_dir/prefix/share/rosidlcpp_generator_c/s10-jazzy-source-v1 ]]; then
        fail "Incomplete S10 build toolchain: $toolchain_dir"
    fi
    ninja_choice=${ninja_choice:-$toolchain_dir/bin/ninja}
    export S10_WORKSPACE_TOOLCHAIN="$toolchain_dir"
    export S10_LLD_BIN_DIR=${S10_LLD_BIN_DIR:-$toolchain_dir}
    export CXXFLAGS=${CXXFLAGS-'--param=ggc-min-heapsize=1048576 --param=ggc-min-expand=150'}
    profile_args=(
        "-DCMAKE_PROJECT_INCLUDE=$root/cmake/s10-lld/S10ApplicationLink.cmake"
        "-DDRDDS_NATIVE_GENERATOR_PREFIX=$toolchain_dir/prefix"
        -DDRDDS_NATIVE_C_TYPESOURCE=ON -DDRDDS_USE_LLD=ON
        "-DS10_CC1PLUS_JEMALLOC=$toolchain_dir/libjemalloc.so.2"
    )
fi
ninja=$(command -v -- "${ninja_choice:-ninja}") || fail 'Ninja is required for the S10 workspace'
ninja=$(realpath -e -- "$ninja")
export CMAKE_GENERATOR=Ninja MAKEFLAGS=-j4 CMAKE_BUILD_PARALLEL_LEVEL=4 CCACHE_DISABLE=1
unset S10_OVERLAP_ACTIVE S10_DRDDS_BUILD_PACKAGE S10_PARENT_BIG4_MASK
export S10_EARLY_GAMEPAD_DIR="$out/gamepad-build"
mkdir -p -- "$out"
exec 9>"$out/.s10-workspace.lock"
flock -x 9
if [[ -f $out/build/CMakeCache.txt ]] &&
    ! grep -Fxq "CMAKE_HOME_DIRECTORY:INTERNAL=$root/tools/s10-workspace" "$out/build/CMakeCache.txt"; then
    echo "A different CMake project already owns $out/build" >&2
    exit 2
fi
touch "$out/COLCON_IGNORE"
args=("${profile_args[@]}" "${cmake_options[@]}" "-DCMAKE_MAKE_PROGRAM=$ninja" -DBUILD_PLATFORM=arm)

cpu_order='5 6 7 4'
unset S10_WORKSPACE_BUSY_CORE_SHARE
if [[ ${S10_FIXED_CPU_ORDER:-0} != 1 ]]; then
    # Rank by busy time in a short sample. Use the fixed order to break ties.
    if read -r -t 0.080 selection < <(
        { cat /proc/stat; sleep 0.06; cat /proc/stat; } | awk -v fixed_order="$cpu_order" '
            /^cpu[4-7] / {
                cpu = substr($1, 4)
                busy = $2 + $3 + $4 + $7 + $8 + $9
                total = busy + $5 + $6
                if (cpu in previous_total && total > previous_total[cpu]) {
                    load[cpu] = 100 * (busy - previous_busy[cpu]) / (total - previous_total[cpu])
                }
                previous_total[cpu] = total
                previous_busy[cpu] = busy
            }
            END {
                split(fixed_order, preference, " ")
                for (i = 1; i <= 4; ++i) {
                    cpu = preference[i]
                    bucket = int(load[cpu] / 10)
                    for (j = i - 1; j > 0 && int(load[order[j]] / 10) > bucket; --j) {
                        order[j + 1] = order[j]
                    }
                    order[j + 1] = cpu
                }
                share = -1
                if (load[order[4]] >= 40 && load[order[3]] < 20)
                    share = load[order[4]] >= 100 ? 0 : int(100 - load[order[4]])
                print share, order[1], order[2], order[3], order[4]
            }'
    ); then
        read -r share cpu_order <<< "$selection"
        if (( share >= 0 )); then
            export S10_WORKSPACE_BUSY_CORE_SHARE=$share
            printf 'S10 CPU %s sampled free share: %s%%\n' "${cpu_order##* }" "$share"
        fi
    else
        echo 'S10 load sample timed out. Using the fixed four-core order.' >&2
    fi
    printf 'S10 big-core dispatch order: %s (4 jobs)\n' "$cpu_order"
fi
export S10_WORKSPACE_CPU_ORDER="$cpu_order"
read -r early_cpu configure_a configure_b configure_c <<< "$cpu_order"

run_gamepad() {
    taskset -c "$early_cpu" bash "$root/tools/s10-parallel/gamepad.bash" \
        "$root/src/S10_sdk_deploy" "$S10_EARLY_GAMEPAD_DIR" \
        -DCMAKE_CXX_COMPILER=aarch64-linux-gnu-g++ -DCMAKE_BUILD_TYPE=Release "${args[@]}" > "$out/early.log" 2>&1
}

run_colcon() {
    "$@" colcon --log-base "$out/log" build --executor sequential \
        --base-paths "$out/colcon-src/drdds" "$out/colcon-src/s10_sdk_deploy" \
        --packages-up-to s10_sdk_deploy --build-base "$out/colcon-build" --install-base "$out/install" \
        --event-handlers desktop_notification- --cmake-args "-DCMAKE_MAKE_PROGRAM=$ninja"
}

worker=
unset S10_WORKSPACE_INSTALL_GATE
if [[ ! -f $out/build/build.ninja ]]; then
    cmake "-DSDK_SOURCE=$root" "-DSDK_OUTPUT=$out" -P "$root/tools/s10-workspace/prepare-install.cmake"
    S10_WORKSPACE_INSTALL_GATE=$(mktemp -d "$out/.s10-install.XXXXXXXX")
    export S10_WORKSPACE_INSTALL_GATE
    exec 8>"$S10_WORKSPACE_INSTALL_GATE/lock"
    flock -x 8
    # Release the installer on all exits. Only a successful build authorizes copying.
    finish() {
        local status=$?
        flock -u 8
        if [[ -n $worker ]]; then wait "$worker" || true; fi
        rm -f -- "$S10_WORKSPACE_INSTALL_GATE"/{ready,complete,lock}
        rmdir -- "$S10_WORKSPACE_INSTALL_GATE"
        return "$status"
    }
    trap finish EXIT
    (exec 8>&-; run_gamepad && run_colcon taskset -c "$early_cpu") &
else
    run_gamepad &
fi
worker=$!
status=0
env S10_PARENT_BIG4_MASK=4-7 taskset -c "$configure_a,$configure_b,$configure_c" cmake -S "$root/tools/s10-workspace" \
    -B "$out/build" -G Ninja "${args[@]}" "-DSDK_SOURCE=$root" "-DSDK_OUTPUT=$out" || status=$?
if [[ -n ${S10_WORKSPACE_INSTALL_GATE:-} ]]; then
    if (( status )); then exit "$status"; fi
    # The installer sleeps on the kernel lock before the four compile jobs start.
    while [[ ! -e $S10_WORKSPACE_INSTALL_GATE/ready ]]; do
        if ! kill -0 "$worker" 2>/dev/null; then
            cat "$out/early.log" >&2
            wait "$worker" || exit "$?"
            echo "colcon exited before preparing the drdds installation" >&2
            exit 1
        fi
        sleep 0.02
    done
else
    wait "$worker" || { cat "$out/early.log" >&2; exit 1; }
    if (( status )); then exit "$status"; fi
fi
task_times=${S10_TASK_TIMES_FILE:-$root/build/s10-task-times.tsv}
mkdir -p -- "$(dirname -- "$task_times")"
export S10_WORKSPACE_CPU_TIMES
S10_WORKSPACE_CPU_TIMES=$(mktemp -d "$out/build/.s10-task-times.XXXXXXXX")
taskset -c "$early_cpu" perl "$root/tools/s10-workspace/cold-costs.pl" "$out/build/build.ninja" "$task_times"
status=0
cmake --build "$out/build" --parallel 4 || status=$?
if (( status )); then
    rm -rf -- "$S10_WORKSPACE_CPU_TIMES"
    exit "$status"
fi
(
    flock -x 7
    perl "$root/tools/s10-workspace/cold-costs.pl" --record "$out/build/.ninja_log" "$task_times"
) 7>"$task_times.lock"
rm -rf -- "$S10_WORKSPACE_CPU_TIMES"
if [[ -n ${S10_WORKSPACE_INSTALL_GATE:-} ]]; then
    touch "$S10_WORKSPACE_INSTALL_GATE/complete"
    flock -u 8
    wait "$worker"; worker=
else
    run_colcon
fi

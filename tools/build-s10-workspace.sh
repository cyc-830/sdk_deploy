#!/usr/bin/env bash
# Build the two native S10 packages in one Ninja graph, then run each package's install recipe.
set -eo pipefail

usage() {
    printf 'Usage: %s [--realtime | --preempt] [--packages-up-to s10_sdk_deploy] [--cmake-args CMAKE_OPTIONS...]\n' "$0"
    printf '       %s OUTPUT [--realtime | --preempt] [CMAKE_OPTIONS...]\n' "$0"
    printf '  --realtime  Adapt to measured CPU load during compilation (default).\n'
    printf '  --preempt   Try SCHED_RR 99, 80, 79, 50 in order, then use normal scheduling. Use only on a stopped test bench.\n'
}

fail() {
    printf '%s\n' "$1" >&2
    exit 2
}

original_args=("$@")
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
out="$root/build/s10-workspace"
explicit_output=false
schedule=
while (( $# )); do
    case $1 in
        -h|--help)
            usage
            exit 0
            ;;
        --realtime|--preempt)
            [[ -z $schedule || $schedule == "${1#--}" ]] || fail 'Choose either --realtime or --preempt'
            schedule=${1#--}
            shift
            ;;
        --packages-up-to)
            [[ ${2:-} == s10_sdk_deploy ]] || fail '--packages-up-to expects s10_sdk_deploy'
            shift 2
            ;;
        --cmake-args)
            shift
            break
            ;;
        -*)
            [[ $explicit_output == true ]] || fail "Unknown workspace argument '$1'. Put CMake options after --cmake-args."
            break
            ;;
        *)
            [[ $explicit_output == false ]] || break
            out=$1
            explicit_output=true
            shift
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
# A capability-bearing taskset or chrt can drop TMPDIR. Preserve it for GCC.
export TMPDIR="${TMPDIR:-${TMP:-$out/tmp}}"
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
build_priority=()
unset S10_WORKSPACE_RR_PRIORITY
if [[ $schedule == preempt ]]; then
    # Probe the actual command. File capabilities can permit RR even with
    # a zero rtprio limit. Never retry a failed build at a lower priority.
    if command -v chrt >/dev/null 2>&1; then
        for rr in 99 80 79 50; do
            if chrt -r "$rr" /bin/true 2>/dev/null; then
                export S10_WORKSPACE_RR_PRIORITY=$rr
                build_priority=(chrt -r "$rr")
                break
            fi
        done
    fi
    if (( ${#build_priority[@]} )); then
        echo "S10 schedule: preempt (native builds, SCHED_RR $S10_WORKSPACE_RR_PRIORITY, no live migrations). Keep robot control stopped." >&2
    else
        schedule=realtime
        echo 'S10 schedule: no usable RR priority. Continuing with load-aware scheduling at inherited priority.' >&2
    fi
else
    echo 'S10 schedule: realtime (load-aware scheduling, inherited process priority)'
fi
mkdir -p -- "$TMPDIR"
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
if [[ -f $out/build/CMakeCache.txt ]]; then
    # CMake may record the logical path used to enter a symlinked checkout.
    cached_source=$(sed -n 's/^CMAKE_HOME_DIRECTORY:INTERNAL=//p' "$out/build/CMakeCache.txt")
    if [[ ! $cached_source -ef "$root/tools/s10-workspace" ]]; then
        fail "CMake cache in $out/build points to '${cached_source:-unknown}', expected '$root/tools/s10-workspace'"
    fi
fi
touch "$out/COLCON_IGNORE"
args=("${profile_args[@]}" "${cmake_options[@]}" "-DCMAKE_MAKE_PROGRAM=$ninja" -DBUILD_PLATFORM=arm)

cpu_order='5 6 7 4'
monitor_hz=${S10_MONITOR_HZ:-1}
if [[ $schedule == preempt ]]; then monitor_hz=0; fi
case $monitor_hz in
    0|0.2|0.5|1) ;;
    *) fail 'S10_MONITOR_HZ must be 0, 0.2, 0.5 or 1' ;;
esac
unset S10_WORKSPACE_SPEEDS S10_WORKSPACE_WATCHER
balancer="$root/tools/s10-workspace/cpu-balance.pl"
# The launcher already runs Bash. On RK3588 a short /proc probe avoids
# starting a second Perl interpreter just to collect two sets of counters.
s10_sample_cores() {
    # This runs in process substitution. Keep sampling off the measured cores.
    taskset -pc 0-3 "$BASHPID" >/dev/null 2>&1 || :
    local cpu a b c d e f run rest pass start end elapsed free i peer
    local -a snapshot=() before=() after=() available=() order=(5 6 7 4)
    start=$EPOCHREALTIME
    snapshot[0]=$(</proc/schedstat)
    sleep 0.020
    end=$EPOCHREALTIME
    snapshot[1]=$(</proc/schedstat)
    elapsed=$(( (${end/./} - ${start/./}) * 1000 ))
    for pass in 0 1; do
        while read -r cpu a b c d e f run rest; do
            [[ $cpu == cpu[4-7] && $run =~ ^[0-9]+$ ]] || continue
            if (( pass == 0 )); then before[${cpu#cpu}]=$run; else after[${cpu#cpu}]=$run; fi
        done <<< "${snapshot[pass]}"
    done
    (( elapsed > 0 && ${#before[@]} == 4 && ${#after[@]} == 4 )) || return 1
    for cpu in 4 5 6 7; do
        free=$((100 - (100 * (after[cpu] - before[cpu]) + elapsed / 2) / elapsed))
        available[cpu]=$(( free < 0 ? 0 : free > 100 ? 100 : free ))
    done
    # Stable descending sort keeps the same tie order as the monitor.
    for i in 1 2 3; do
        cpu=${order[i]}
        for ((peer=i; peer>0 && available[order[peer-1]]<available[cpu]; --peer)); do
            order[peer]=${order[peer-1]}
        done
        order[peer]=$cpu
    done
    printf '%s|%s\n' "${order[*]}" "${available[*]}"
}
sample_us=0
if [[ ${S10_FIXED_CPU_ORDER:-0} != 1 ]]; then
    sample_start=$EPOCHREALTIME
    if IFS='|' read -r -t 0.060 order speeds < <(
        if [[ ! -r /proc/schedstat ]] || ! s10_sample_cores; then
            taskset -c 0-3 perl "$balancer" --sample 2>/dev/null || perl "$balancer" --sample
        fi
    ); then
        cpu_order=$order
        export S10_WORKSPACE_SPEEDS="$speeds"
        printf 'S10 CPU 4-7 available (%%): %s\n' "$speeds"
    else
        # A delayed startup sample must not disable live measurements.
        export S10_WORKSPACE_SPEEDS="100 100 100 100"
        echo 'S10 initial sample unavailable. Starting with equal CPU weights.' >&2
    fi
    sample_end=$EPOCHREALTIME
    sample_us=$(( ${sample_end/./} - ${sample_start/./} ))
    printf 'S10 big-core dispatch order: %s (4 jobs)\n' "$cpu_order"
fi
export S10_WORKSPACE_CPU_ORDER="$cpu_order"
read -r configure_cpu early_cpu install_cpu probe_cpu <<< "$cpu_order"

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

# For the default command let Ninja track CMake inputs between builds. Explicit
# overrides may execute arbitrary CMake code, so always replay those requests.
configure_stamp="$out/build/.s10-configure"
configure_key=
if [[ $explicit_output == false && ${#cmake_options[@]} == 0 &&
      -z ${S10_ROS_SETUP:-} && -z ${CMAKE_TOOLCHAIN_FILE:-} ]]; then
    # Include the resolved environment, not the live dispatch plan or PID.
    configure_key=$(
        {
            printf '%s\0' "$root" "$out" "${args[@]}"
            env -0 | LC_ALL=C grep -zvE '^(_|SHLVL|OLDPWD|S10_WORKSPACE_(CPU_ORDER|SPEEDS|RR_PRIORITY))=' |
                LC_ALL=C sort -z
        } | sha256sum
    )
fi
reuse_config=false
if [[ -n $configure_key && -f $configure_stamp && -f $out/build/build.ninja &&
      -f $out/build/CMakeCache.txt && -f $out/gamepad-build/build.ninja &&
      "$(<"$configure_stamp")" == "$configure_key" ]]; then
    reuse_config=true
fi

worker=
early_worker=
probe_worker=
unset S10_WORKSPACE_INSTALL_GATE S10_WORKSPACE_PROBE
if [[ ! -f $out/build/build.ninja || $reuse_config == true ]]; then
    S10_WORKSPACE_INSTALL_GATE=$(mktemp -d "$out/.s10-install.XXXXXXXX")
    export S10_WORKSPACE_INSTALL_GATE
    exec 8>"$S10_WORKSPACE_INSTALL_GATE/lock"
    flock -x 8
    # Release the installer on all exits. Only a successful build authorizes copying.
    finish() {
        local status=$?
        flock -u 8
        if [[ -n $probe_worker ]]; then wait "$probe_worker" || true; fi
        if [[ -n $early_worker ]]; then wait "$early_worker" || true; fi
        if [[ -n $worker ]]; then wait "$worker" || true; fi
        rm -f -- "$S10_WORKSPACE_INSTALL_GATE"/{ready,complete,lock,finder,finder.tmp,finder.*.cmake,finder.*.tmp}
        rmdir -- "$S10_WORKSPACE_INSTALL_GATE"
        return "$status"
    }
    trap finish EXIT
    # The fourth core can probe the native dependencies while CMake checks
    # the compilers. A delayed or failed probe must not block configuration.
    if [[ -n $configure_key && ! -e $out/build/CMakeCache.txt && $ROS_DISTRO == jazzy &&
          -z ${CC:-}${CXX:-}${VIRTUAL_ENV:-}${CONDA_PREFIX:-} ]] && command -v timeout >/dev/null; then
        export S10_WORKSPACE_PROBE="$S10_WORKSPACE_INSTALL_GATE/finder"
        (exec 8>&-; exec timeout -k 1s 2s taskset -c "$probe_cpu" cmake "-Ddest=$S10_WORKSPACE_PROBE" \
            -P "$root/tools/s10-workspace/discover.cmake" >"$out/discover.log" 2>&1) &
        probe_worker=$!
    fi
    cmake "-DSDK_SOURCE=$root" "-DSDK_OUTPUT=$out" -P "$root/tools/s10-workspace/prepare-install.cmake"
    # Preparing the colcon wrappers needs neither the gamepad archive nor the
    # generated headers. The gate above still blocks installation until success.
    if [[ $reuse_config == false ]]; then
        (exec 8>&-; run_gamepad) &
        early_worker=$!
    fi
    (exec 8>&-; run_colcon taskset -c "$install_cpu") &
    worker=$!
else
    run_gamepad &
    worker=$!
fi
status=0
if [[ $reuse_config == true ]]; then
    # Prepare the installer concurrently. Its lock is only released after
    # a successful build or an abort, just as on the initial build.
    # Refresh the manifest (including CONFIGURE_DEPENDS) before assigning CPU
    # costs. The graph still checks and builds the gamepad and gain publisher.
    env S10_PARENT_BIG4_MASK=4-7 taskset -c "$configure_cpu" "$ninja" -C "$out/build" -j4 build.ninja
else
    rm -f -- "$configure_stamp"
    env S10_PARENT_BIG4_MASK=4-7 taskset -c "$configure_cpu" cmake -S "$root/tools/s10-workspace" \
        -B "$out/build" -G Ninja "${args[@]}" "-DSDK_SOURCE=$root" "-DSDK_OUTPUT=$out" || status=$?
fi
if [[ -n $early_worker ]]; then
    if (( status )); then exit "$status"; fi
    if [[ -n $probe_worker ]]; then
        wait "$probe_worker" || true
        probe_worker=
        unset S10_WORKSPACE_PROBE
    fi
    wait "$early_worker" || { cat "$out/early.log" >&2; exit 1; }
    early_worker=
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
elif [[ $reuse_config == false ]]; then
    wait "$worker" || { cat "$out/early.log" >&2; exit 1; }
    if (( status )); then exit "$status"; fi
fi

if [[ $reuse_config == false && -n $configure_key ]]; then
    printf '%s\n' "$configure_key" >"$configure_stamp"
fi
plan_start=$EPOCHREALTIME
task_times=${S10_TASK_TIMES_FILE:-$root/build/s10-task-times.tsv}
if [[ -n ${S10_TASK_TIMES_FILE:-} || ! -d $root/build ]]; then
    mkdir -p -- "$(dirname -- "$task_times")"
fi
export S10_WORKSPACE_CPU_TIMES
S10_WORKSPACE_CPU_TIMES=$(mktemp -d "$out/build/.s10-task-times.XXXXXXXX")
taskset -c "$configure_cpu" perl "$root/tools/s10-workspace/cold-costs.pl" "$out/build/build.ninja" "$task_times"
plan_end=$EPOCHREALTIME
plan_us=$(( ${plan_end/./} - ${plan_start/./} ))
printf 'S10 dispatch time (us): sample=%d plan=%d total=%d\n' "$sample_us" "$plan_us" "$((sample_us + plan_us))"
if [[ $monitor_hz != 0 && -s $S10_WORKSPACE_CPU_TIMES/plan.tsv ]]; then
    mkfifo "$S10_WORKSPACE_CPU_TIMES/events"
    exec 6<>"$S10_WORKSPACE_CPU_TIMES/events"
    taskset -c 0-3 perl "$balancer" "$out/build/.s10-cpu-slots" "$monitor_hz" "$$" \
        > "$out/s10-balance.log" 2>&1 &
    export S10_WORKSPACE_WATCHER=$!
elif [[ -e $out/s10-balance.log ]]; then
    echo 'Live migration disabled for this build.' > "$out/s10-balance.log"
fi
status=0
# The dispatcher must run at the same priority as its workers. Otherwise a
# compiler on an isolated core can stall Ninja even when other cores are free.
"${build_priority[@]}" cmake --build "$out/build" --parallel 4 || status=$?
if [[ -n ${S10_WORKSPACE_WATCHER:-} ]]; then
    kill "$S10_WORKSPACE_WATCHER" 2>/dev/null || true
    wait "$S10_WORKSPACE_WATCHER" || echo 'S10 monitor stopped. See s10-balance.log' >&2
    exec 6>&-
    unset S10_WORKSPACE_WATCHER
fi
for launch in "$S10_WORKSPACE_CPU_TIMES"/start-*.tsv; do
    [[ -s $launch ]] || continue
    IFS=$'\t' read -r target plan cpu wait_us < "$launch"
    printf 'S10 dispatch plan=%s CPU=%s wait_us=%s %s\n' "$plan" "$cpu" "$wait_us" "$target"
done
if (( status )); then
    rm -rf -- "$S10_WORKSPACE_CPU_TIMES"
    exit "$status"
fi
if [[ -n ${S10_WORKSPACE_INSTALL_GATE:-} ]]; then
    touch "$S10_WORKSPACE_INSTALL_GATE/complete"
    flock -u 8
    wait "$worker"; worker=
else
    run_colcon
fi
(
    flock -x 7
    perl "$root/tools/s10-workspace/cold-costs.pl" --record "$out/build/.ninja_log" "$task_times"
) 7>"$task_times.lock"
rm -rf -- "$S10_WORKSPACE_CPU_TIMES"

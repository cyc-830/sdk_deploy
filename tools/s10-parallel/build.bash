#!/usr/bin/env bash
# Called in the drdds build directory by the outer colcon CMake task.
set -eo pipefail
real=$1
out=$S10_BUILD_OUTPUT
src=$S10_BUILD_SOURCE
app=$out/build/s10_sdk_deploy
state=$(mktemp -d "$out/.s10-ninja/jobs.XXXXXXXX")
trap 'rm -f -- "$state/tokens"' EXIT
mkfifo -- "$state/tokens"
exec 9<>"$state/tokens"
# Each sibling owns one implicit slot, leaving two transferable slots.
printf '++' >&9
export MAKEFLAGS="-j --jobserver-auth=fifo:$state/tokens"

# Use the actual producer rules. Creating their parent directories also makes
# the exported include paths valid while CMake configures the consumer.
"$real" -t targets all > "$state/drdds-targets"
"$real" -t inputs all > "$state/drdds-inputs"
awk -F ': ' 'NR==FNR {inputs[$0]=1; next}
    $2 == "CUSTOM_COMMAND" && $1 in inputs && $1 ~ /\.(h|hh|hpp|hxx)$/ {print $1}' \
    "$state/drdds-inputs" "$state/drdds-targets" > "$state/headers"
mapfile -t headers < "$state/headers"
(( ${#headers[@]} )) || { echo "No generated drdds headers found" >&2; exit 1; }
while IFS= read -r header; do
    case $header in
        "$PWD"/*) ;;
        /*|../*|*/../*) continue;;
        *) header=$PWD/$header;;
    esac
    printf '%s\n' "${header%/*}"
done < <(awk -F ': ' '$2 == "CUSTOM_COMMAND" && $1 ~ /\.(h|hh|hpp|hxx)$/ {print $1}' "$state/drdds-targets") | sort -u | xargs -r -d '\n' mkdir -p --
mkdir -p -- "$app"
ln -s -- "$PWD/.s10-cpu-slots" "$app/.s10-cpu-slots"
mapfile -d '' -t args < "$out/.s10-ninja/cmake-args"
configure() (
    export S10_DRDDS_BUILD_PACKAGE=$PWD/s10-build-package S10_PARENT_BIG4_MASK=4-7
    export MAKEFLAGS=-j1 CMAKE_BUILD_PARALLEL_LEVEL=1
    # ament records installed parent prefixes when the consumer is configured.
    mkdir -p -- "$out/install/drdds"
    export AMENT_PREFIX_PATH="$out/install/drdds${AMENT_PREFIX_PATH:+:$AMENT_PREFIX_PATH}"
    export CMAKE_PREFIX_PATH="$out/install/drdds${CMAKE_PREFIX_PATH:+:$CMAKE_PREFIX_PATH}"
    "$src/cmake/s10-build-cpu" "$PWD/.s10-cpu-slots" compile \
        colcon --log-base "$state/colcon" build --executor sequential \
        --base-paths "$src/src/S10_sdk_deploy" --packages-select s10_sdk_deploy \
        --build-base "$out/build" --install-base "$out/install" \
        --event-handlers desktop_notification- --cmake-target help --cmake-args "${args[@]}"
)
configure > "$state/configure.log" 2>&1 & config_pid=$!
# Drain the producer before reporting an early failure; the outer colcon can
# safely retry a partial build using its normal package ordering.
status=0
"$real" "${headers[@]}" > "$state/headers.log" 2>&1 || status=$?
if (( status != 0 )); then
    wait "$config_pid" || true
    cat "$state/headers.log" >&2
    exit "$status"
fi
( trap "printf '+' >&9" EXIT; "$real" ) & producer_pid=$!
if wait "$config_pid"; then
    compile_objects() {
        "$real" -C "$app" -t inputs all > "$state/default-inputs" || return
        "$real" -C "$app" -t targets all > "$state/app-targets" || return
        awk -F ': ' 'NR==FNR {if ($0 ~ /\.o$/) inputs[$0]=1; next}
            $2 ~ /^(C|CXX)_COMPILER__/ && $1 in inputs {print $1}' \
            "$state/default-inputs" "$state/app-targets" > "$state/objects" || return
        local objects
        mapfile -t objects < "$state/objects"
        if (( ${#objects[@]} )); then "$real" -C "$app" "${objects[@]}"; fi
    }
    compile_objects || status=$?
else
    status=$?
    cat "$state/configure.log" >&2
fi
printf '+' >&9
wait "$producer_pid" || status=$?
exit "$status"

#!/usr/bin/env bash
set -euo pipefail
src=$1
build=$2
shift 2
mkdir -p -- "$build"
# The early job and a normal cmake --build can arrive in either order.
exec 8>"$build/.s10-gamepad.lock"
flock -x 8
export S10_PARENT_BIG4_MASK=4-7
cmake -S "$src" -B "$build" -G Ninja "$@" -DBUILD_PLATFORM=arm -DS10_GAMEPAD_ONLY=ON
priority=()
if [[ ${S10_WORKSPACE_PREEMPT:-0} == 1 ]]; then priority=(chrt -r 99); fi
"${priority[@]}" cmake --build "$build" --target interface s10_publish_policy_image --parallel 1

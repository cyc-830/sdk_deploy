#!/usr/bin/env bash
# Overlap official bytecode-tool startup with a direct default CMake install.
set -u
cmake=$1
build=$2
interpreter=$3
site=$4
mapfile -d '' -t invocation < "/proc/$PPID/cmdline" || exit 125
if (( ${#invocation[@]} != 3 )) || [[ ! /proc/$PPID/exe -ef "$cmake" ||
    ${invocation[1]} != --install || ${invocation[2]} != "$build" ||
    -n ${DESTDIR:-} || -n ${PYTHONINSPECT:-} ]]; then exit 125; fi
allowed=false
while read -r key mask _; do
  if [[ $key == Cpus_allowed_list: ]]; then
    [[ $mask == 4-7 ]] && allowed=true
    break
  fi
done < /proc/self/status
[[ $allowed == true ]] || exit 125
[[ $(< /sys/devices/system/cpu/isolated) == 4-7 ]] || exit 125
# Duplicate stdout outside the coprocess so the official tool retains its log.
exec {log_fd}>&1
coproc BINDINGS { exec taskset -c 5 "$interpreter" -m compileall -i - "$site" >&"$log_fd"; }
pid=$BINDINGS_PID
gate=${BINDINGS[1]}
stop_worker() { kill "$pid" 2>/dev/null || true; wait "$pid" 2>/dev/null || true; }
trap stop_worker EXIT
trap 'exit 1' HUP INT TERM
taskset -c 4 "$cmake" -D_drdds_supervised=ON -P "$build/cmake_install.cmake" || exit 1
exec {gate}>&-
wait "$pid" || exit 1
trap - EXIT HUP INT TERM

s10_select_ninja() {
    local state=$out/.s10-ninja
    local helper binary arg version major minor
    helper=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
    binary=$(realpath -e -- "$S10_OVERLAP_NINJA")
    [[ -x $binary ]] || { echo "Ninja is not executable: $binary" >&2; return 1; }
    [[ $binary != "$helper/ninja" ]] || { echo "Select the Ninja executable itself" >&2; return 1; }
    version=$("$binary" --version)
    if [[ $version =~ ^([0-9]+)\.([0-9]+) ]]; then
        major=${BASH_REMATCH[1]}; minor=${BASH_REMATCH[2]}
    else echo "Unrecognized Ninja version: $version" >&2; return 1; fi
    if (( major < 1 || (major == 1 && minor < 14) )); then
        echo "Parallel package builds require Ninja 1.14 or later with FIFO wakeups" >&2; return 1
    fi
    for arg in "$@"; do
        case $arg in -DCMAKE_MAKE_PROGRAM[:=]*|CMAKE_MAKE_PROGRAM[:=]*)
            echo "Select one Ninja using S10_OVERLAP_NINJA or CMAKE_MAKE_PROGRAM" >&2; return 1;;
        esac
    done
    mkdir -p -- "$state"
    if [[ -L $state/ninja-real && $(readlink -- "$state/ninja-real") != "$binary" ]]; then
        echo "This build tree already uses another Ninja executable" >&2; return 1
    fi
    ln -sfn -- "$binary" "$state/ninja-real"
    ln -sfn -- "$helper/ninja" "$state/ninja"
    export PATH="$state:$PATH"
    # Both the standard path and upstream checkouts can use exactly the same tool.
    if [[ ${ROS_DISTRO:-} == jazzy && -e $repo/tools/s10-parallel/ExportDrdds.cmake && ! -e $out/build/drdds && ! -e $out/build/s10_sdk_deploy ]]; then
        export S10_OVERLAP_ACTIVE=1 S10_BUILD_OUTPUT=$out S10_BUILD_SOURCE=$repo
        printf '%s\0' -DBUILD_PLATFORM=arm "$@" "-DCMAKE_MAKE_PROGRAM=$state/ninja" > "$state/cmake-args"
    fi
}

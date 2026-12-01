#!/usr/bin/env bash
# Build the optional C message generator for the S10 Jazzy arm64 profile.
set -euo pipefail
if (( $# != 3 )); then
    echo "Usage: $0 rosidlcpp-checkout rosidlcpp-0.5.0-prefix new-build-directory" >&2
    exit 2
fi
checkout=$(realpath "$1")
original=$(realpath "$2")
reference=${S10_ROS_PREFIX:-/opt/ros/jazzy}/share/rosidl_generator_c/resource/full__description.c.em
here=$(cd "$(dirname "$0")" && pwd)
revision=a0790a4f6044ddbb3224451c0c1e7585e5a58b86
expected=6cfbcba69a493201bb3c5c839f98888769a10d56ae0e82aeba5a3bd461febf69
if [[ $(sha256sum "$reference" | cut -d' ' -f1) != "$expected" ]]; then
    echo "The installed Jazzy C template differs from the profile tested on 106" >&2
    exit 1
fi
# The new directory keeps both the patched source and the private tool prefix.
mkdir -- "$3"
work=$(cd "$3" && pwd)
git -C "$checkout" archive "$revision" rosidlcpp_generator_c | tar -C "$work" -xmf -
patch -d "$work" -p1 < "$here/rosidlcpp-c-jazzy-source.patch"
mkdir "$work/prefix"
cp -r "$original"/{lib,share} "$work/prefix/"
exe=rosidlcpp_generator_c
share=$work/prefix/share/$exe
binary=$work/prefix/lib/$exe/$exe
template=$share/resource/full__description.c.template
cp "$work/$exe/resource/full__description.c.template" "$template"
g++ -std=gnu++20 -O3 -DNDEBUG -I"$work/$exe/include" -I"$original/include" \
    "$work/$exe/src/$exe/$exe.cpp" -L"$original/lib" \
    -lrosidlcpp_generator_core -lrosidlcpp_parser -lfmt -o "$binary"
sha256sum "$binary" "$template" "$reference" | cut -d' ' -f1 > "$share/s10-jazzy-source-v1"
printf 'DRDDS_NATIVE_GENERATOR_PREFIX=%s\n' "$work/prefix"

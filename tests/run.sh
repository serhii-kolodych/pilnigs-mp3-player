#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
build_dir=$(mktemp -d "${TMPDIR:-/tmp}/pilnigs-tests.XXXXXXXX")
trap 'rm -rf "$build_dir"' EXIT
sources=()
for source in src/*.m; do
    if [[ "$source" != src/main.m ]]; then
        sources+=("$source")
    fi
done
printf '%s\n' "${sources[@]}" tests/*.m | xargs -P 4 -I{} bash -c '
    clang -fobjc-arc -Wall -Wno-deprecated-declarations -Isrc -c "$1" -o "$2/$(basename "$1" .m).o"
' _ {} "$build_dir"
clang -fobjc-arc "$build_dir"/*.o \
    -framework Cocoa -framework AVFoundation -framework CoreMedia -framework AudioToolbox \
    -framework CoreAudio -framework Accelerate -framework MediaPlayer -lsqlite3 \
    -o "$build_dir/PilnigsTests"
"$build_dir/PilnigsTests" "$build_dir" "$@"

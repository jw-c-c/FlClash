#!/usr/bin/env bash
set -euo pipefail
bin="$ANDROID_NDK_HOME/toolchains/llvm/prebuilt/linux-x86_64/bin"
dir=android/service/src/main/jniLibs/arm64-v8a
mkdir -p "$dir"
"$bin/aarch64-linux-android24-clang" -O2 -fPIC -shared -Wall -Werror -Wl,-z,max-page-size=16384 \
    tool/android/mesh.c -o "$dir/libmesh_bridge.so"

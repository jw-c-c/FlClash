#!/usr/bin/env bash
set -euo pipefail

root="$(pwd)"
work="${RUNNER_TEMP:-/tmp}/flclash-easytier"
target=aarch64-linux-android
revision=f7d6fc8787a89407ea69a82c8570928bce96fc5f
ndk_bin="${ANDROID_NDK_HOME:?}/toolchains/llvm/prebuilt/linux-x86_64/bin"
mkdir -p "$work"
git -C "$work" init -q
git -C "$work" fetch --depth 1 https://github.com/EasyTier/EasyTier.git "$revision"
git -C "$work" reset --hard FETCH_HEAD
git -C "$work" apply "$root/tool/android/easytier.patch"
cp tool/android/easytier-jni.rs "$work/easytier-contrib/easytier-android-jni/src/flclash.rs"
export CARGO_TARGET_AARCH64_LINUX_ANDROID_LINKER="$ndk_bin/aarch64-linux-android24-clang"
export CC_aarch64_linux_android="$CARGO_TARGET_AARCH64_LINUX_ANDROID_LINKER"
export CXX_aarch64_linux_android="$ndk_bin/aarch64-linux-android24-clang++"
export AR_aarch64_linux_android="$ndk_bin/llvm-ar"
export BINDGEN_EXTRA_CLANG_ARGS_aarch64_linux_android="--sysroot=$ndk_bin/../sysroot --target=aarch64-linux-android24"
(
  cd "$work"
  cargo +1.100.0 build --locked --release --target "$target" -p easytier-android-jni
)
install -Dm755 "$work/target/$target/release/libeasytier_android_jni.so" \
  android/service/src/main/jniLibs/arm64-v8a/libeasytier_android_jni.so
install -Dm644 "$work/LICENSE" android/app/src/main/assets/easytier-LICENSE

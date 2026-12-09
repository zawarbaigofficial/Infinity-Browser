#!/usr/bin/env bash
# Build rust_core for Android and copy the libraries into the app.
#
# Requirements:
#   rustup target add aarch64-linux-android armv7-linux-androideabi x86_64-linux-android
#   Android NDK (set ANDROID_NDK_HOME, or install via Android Studio)
#
# Usage: ./build_android.sh [release|debug]
set -euo pipefail

PROFILE="${1:-release}"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
JNI_DIR="$ROOT/../android/app/src/main/jniLibs"

NDK="${ANDROID_NDK_HOME:-${ANDROID_NDK_ROOT:-}}"
if [[ -z "$NDK" || ! -d "$NDK" ]]; then
  echo "Set ANDROID_NDK_HOME to your NDK folder (for example ~/Android/Sdk/ndk/27.0.12077973)." >&2
  exit 1
fi

HOST_TAG="linux-x86_64"
case "$(uname -s)" in
  Darwin) HOST_TAG="darwin-x86_64" ;;
esac
TOOLCHAIN="$NDK/toolchains/llvm/prebuilt/$HOST_TAG/bin"
API=23

build_target() {
  local target="$1" abi="$2" clang="$3"
  local cc="$TOOLCHAIN/${clang}${API}-clang"
  local ar="$TOOLCHAIN/llvm-ar"
  local upper
  upper="$(echo "$target" | tr 'a-z-' 'A-Z_')"

  echo "==> $abi ($target)"
  env \
    "CARGO_TARGET_${upper}_LINKER=$cc" \
    "CC_${target}=$cc" \
    "AR_${target}=$ar" \
    cargo build --manifest-path "$ROOT/Cargo.toml" --target "$target" \
      ${PROFILE:+$( [[ "$PROFILE" == "release" ]] && echo --release )}

  mkdir -p "$JNI_DIR/$abi"
  local out="debug"
  [[ "$PROFILE" == "release" ]] && out="release"
  cp "$ROOT/target/$target/$out/librust_core.so" "$JNI_DIR/$abi/librust_core.so"
}

build_target aarch64-linux-android arm64-v8a aarch64-linux-android
build_target armv7-linux-androideabi armeabi-v7a armv7a-linux-androideabi
build_target x86_64-linux-android x86_64 x86_64-linux-android

echo "Done. Libraries copied to $JNI_DIR"

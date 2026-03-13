#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$SCRIPT_DIR"

# Defaults
DEV_BUILD=false
INSTALL=false

usage() {
    echo "Usage: $0 [--dev] [--install]"
    echo "  --dev      Build with local dev server URLs (http://10.0.2.2:8080)"
    echo "  --install  Install APK via adb after build"
    exit 1
}

while [[ $# -gt 0 ]]; do
    case $1 in
        --dev) DEV_BUILD=true; shift ;;
        --install) INSTALL=true; shift ;;
        -h|--help) usage ;;
        *) echo "Unknown option: $1"; usage ;;
    esac
done

# Validate dependencies
for cmd in cmake make apktool jarsigner; do
    if ! command -v "$cmd" &>/dev/null; then
        echo "Error: $cmd not found in PATH"
        exit 1
    fi
done

if [[ -z "${NDK_HOME:-}" ]]; then
    echo "Error: NDK_HOME not set"
    exit 1
fi

TOOLCHAIN="$NDK_HOME/build/cmake/android.toolchain.cmake"
if [[ ! -f "$TOOLCHAIN" ]]; then
    echo "Error: Android NDK toolchain not found at $TOOLCHAIN"
    exit 1
fi

CMAKE_EXTRA_FLAGS=""
if [[ "$DEV_BUILD" == "true" ]]; then
    CMAKE_EXTRA_FLAGS="-DCMAKE_CXX_FLAGS=-DZCR_DEV_BUILD"
    echo "==> Dev build enabled (URLs point to 10.0.2.2:8080)"
fi

# Build native lib (armeabi-v7a only — arm64 not supported due to 32-bit dlopen)
echo "==> Building native lib (armeabi-v7a)"
BUILD_DIR="src/lib/cpp/build-armeabi-v7a"
mkdir -p "$BUILD_DIR"
cmake -S src/lib/cpp -B "$BUILD_DIR" \
    -DCMAKE_TOOLCHAIN_FILE="$TOOLCHAIN" \
    -DANDROID_ABI=armeabi-v7a \
    -DANDROID_PLATFORM=android-21 \
    $CMAKE_EXTRA_FLAGS
make -C "$BUILD_DIR" -j"$(sysctl -n hw.ncpu 2>/dev/null || nproc)"

# Run Go build tool
echo "==> Running build tool"
go run ./tool/build_tool/ -i src/ -o build/

# Copy native libs into build
echo "==> Copying native libs"
mkdir -p build/lib/armeabi
cp "$BUILD_DIR/libZombieCafeExtension.so" build/lib/armeabi/

# Package APK
echo "==> Building APK"
apktool b ./build -o ./build/out/out.apk

# Sign APK
echo "==> Signing APK"
KEYSTORE_PASS="${KEYSTORE_PASS:-zombiecafe}"
KEYSTORE_ALIAS="${KEYSTORE_ALIAS:-alias_name}"
jarsigner -verbose -sigalg SHA1withRSA -digestalg SHA1 \
    -keystore debug.keystore -storepass "$KEYSTORE_PASS" \
    ./build/out/out.apk "$KEYSTORE_ALIAS"

echo "==> APK built: build/out/out.apk"

# Install if requested
if [[ "$INSTALL" == "true" ]]; then
    if ! command -v adb &>/dev/null; then
        echo "Error: adb not found in PATH"
        exit 1
    fi
    echo "==> Installing APK"
    adb install -r ./build/out/out.apk
fi

echo "==> Done"

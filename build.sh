#!/bin/sh
# WXCorner 构建脚本
# 产出: WXCorner.dylib (arm64, iOS 14+，已 ad-hoc 签名，可直接注入签名)
#
# macOS 上直接跑（走 Xcode 命令行工具）；Linux 上走内置 iOS 交叉工具链。
set -eu

cd "$(dirname "$0")"

OUT_NAME="WXCorner.dylib"
MIN_IOS="14.0"
ARCH="arm64"

if command -v xcrun >/dev/null 2>&1 && xcrun --find clang >/dev/null 2>&1; then
    # ---------- macOS ----------
    SDK="$(xcrun --sdk iphoneos --show-sdk-path)"
    CC="$(xcrun --sdk iphoneos --find clang)"
    xcrun --sdk iphoneos --find clang >/dev/null
    CFLAGS="-target ${ARCH}-apple-ios${MIN_IOS} -isysroot ${SDK} -fobjc-arc -O2 -fvisibility=hidden -I."
    mkdir -p build
    $CC $CFLAGS -c WXCorner.m -o build/WXCorner.o
    $CC $CFLAGS -c WXCornerSettingsController.m -o build/WXCornerSettingsController.o
    $CC $CFLAGS -dynamiclib \
        -install_name @executable_path/${OUT_NAME} \
        -framework UIKit -framework Foundation -framework QuartzCore -framework CoreGraphics \
        -o ${OUT_NAME} build/WXCorner.o build/WXCornerSettingsController.o
    echo "OK -> ${OUT_NAME}"
    exit 0
fi

# ---------- Linux (内置交叉工具链) ----------
TC="${IOS_TC:-/opt/deepbot-toolchain/ios-1130-r1/swift/usr/bin}"
SDK="${IOS_SDK:-/opt/deepbot-toolchain/ios-sdk-26.5-1130/darwin.artifactbundle/Developer/Platforms/iPhoneOS.platform/Developer/SDKs/iPhoneOS.sdk}"
LD="${IOS_LD:-/opt/deepbot-toolchain/ios-sdk-26.5-1130/darwin.artifactbundle/toolset/bin/ld64.lld}"
SDK_VER="${IOS_SDK_VER:-26.5}"

CC="$TC/clang"

mkdir -p build
$CC -target ${ARCH}-apple-ios${MIN_IOS} -isysroot "$SDK" -fobjc-arc -O2 \
    -fvisibility=hidden -I. -c WXCorner.m -o build/WXCorner.o
$CC -target ${ARCH}-apple-ios${MIN_IOS} -isysroot "$SDK" -fobjc-arc -O2 \
    -fvisibility=hidden -I. -c WXCornerSettingsController.m -o build/WXCornerSettingsController.o

"$LD" -arch ${ARCH} -platform_version ios ${MIN_IOS} ${SDK_VER} \
    -dylib -adhoc_codesign \
    -syslibroot "$SDK" \
    -install_name @executable_path/${OUT_NAME} \
    -o ${OUT_NAME} \
    build/WXCorner.o build/WXCornerSettingsController.o \
    -L"$SDK/usr/lib" -lSystem \
    -framework UIKit -framework Foundation -framework QuartzCore -framework CoreGraphics

echo "OK -> ${OUT_NAME}"

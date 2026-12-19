#!/bin/bash
# Build a universal app and a drag-to-Applications disk image.
set -euo pipefail
cd "$(dirname "$0")"
build="${BUILD_DIR:-$PWD/.build}/release"
mkdir -p "$build"
temp=$(mktemp -d "$build/stage.XXXXXX")
image="$temp/image"
app="$image/PortEmber.app"
BUILD_DIR="$build/native" ./build.sh "$app"
exe="$app/Contents/MacOS/PortEmber"
case "$(uname -m)" in
    arm64) other=x86_64 ;;
    x86_64) other=arm64 ;;
    *) echo "Unsupported build host" >&2; exit 1 ;;
esac
export CLANG_MODULE_CACHE_PATH="$build/cache"
mkdir -p "$CLANG_MODULE_CACHE_PATH"
target="$other-apple-macos14.0"
clang -target "$target" -O2 -c Sensors.c -o "$temp/sensors.o"
clang -target "$target" -O2 -c Probe.c -o "$temp/probe.o"
swiftc -target "$target" -O -whole-module-optimization -import-objc-header Probe.h \
    "$temp/probe.o" "$temp/sensors.o" -framework IOKit Server.swift Hardware.swift \
    Classic.swift ThermalUI.swift Activity.swift ActivityUI.swift Model.swift Mark.swift \
    Dashboard.swift main.swift -o "$temp/other"
lipo -create "$exe" "$temp/other" -output "$temp/universal"
mv "$temp/universal" "$exe"
lipo "$exe" -verify_arch arm64 x86_64
sign=(--sign -)
if [[ -n "${SIGN_IDENTITY:-}" ]]; then
    sign=(--sign "$SIGN_IDENTITY" --timestamp --options runtime)
fi
codesign --force "${sign[@]}" "$app"
codesign --verify --strict --all-architectures "$app"
ln -s /Applications "$image/Applications"
dmg="$temp/PortEmber.dmg"
hdiutil create -quiet -format UDZO -fs HFS+ -volname PortEmber -srcfolder "$image" "$dmg"
if [[ -n "${SIGN_IDENTITY:-}" ]]; then
    codesign --sign "$SIGN_IDENTITY" --timestamp "$dmg"
    codesign --verify --strict "$dmg"
    if [[ -n "${NOTARY_PROFILE:-}" ]]; then
        xcrun notarytool submit "$dmg" --keychain-profile "$NOTARY_PROFILE" --wait
        xcrun stapler staple "$dmg"
        xcrun stapler validate "$dmg"
    fi
fi
hdiutil verify -quiet "$dmg"
(cd "$temp" && shasum -a 256 PortEmber.dmg > SHA256SUMS)
echo "Release files in $temp"

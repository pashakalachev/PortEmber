#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
build="${BUILD_DIR:-$PWD/.build}"
app="${1:-$build/PortEmber.app}"
mkdir -p "$build/cache" "$app/Contents/MacOS" "$app/Contents/Resources"
export MACOSX_DEPLOYMENT_TARGET=14.0
export CLANG_MODULE_CACHE_PATH="$build/cache"
cp Info.plist "$app/Contents/Info.plist"
clang -O2 -c Sensors.c -o "$build/sensors.o"
clang -O2 -c Probe.c -o "$build/probe.o"
if [[ ! -e "$build/PortEmber.icns" || Mark.swift -nt "$build/PortEmber.icns" || Icon.swift -nt "$build/PortEmber.icns" ]]; then
    swiftc Mark.swift Icon.swift -o "$build/icons"
    "$build/icons" "$build/PortEmber.icns"
fi
cp "$build/PortEmber.icns" "$app/Contents/Resources/"
swiftc -O -whole-module-optimization -import-objc-header Probe.h "$build/probe.o" "$build/sensors.o" -framework IOKit Server.swift Hardware.swift Classic.swift ThermalUI.swift Activity.swift ActivityUI.swift Model.swift Mark.swift Dashboard.swift main.swift -o "$app/Contents/MacOS/PortEmber"
codesign --force --sign - --identifier io.github.pashakalachev.PortEmber "$app"
codesign --verify --strict "$app"

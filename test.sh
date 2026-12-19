#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
build="${BUILD_DIR:-$PWD/.build}"
mkdir -p "$build/cache"
export CLANG_MODULE_CACHE_PATH="$build/cache"
clang -O2 -c Sensors.c -o "$build/test-sensors.o"
clang -O2 -c Probe.c -o "$build/test-probe.o"
swiftc -import-objc-header Probe.h "$build/test-probe.o" "$build/test-sensors.o" -framework IOKit Server.swift Hardware.swift Activity.swift ThermalTests.swift Tests.swift -o "$build/test"
"$build/test"

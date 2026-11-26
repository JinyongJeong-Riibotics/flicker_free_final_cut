#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LOCAL="$ROOT/vendor-downloads/fxplug-4.3.6/FxPlugSDK.pkg/Payload/Library/Developer"
if [[ ! -d "$LOCAL/SDKs/FxPlug.sdk" ]]; then LOCAL=/Library/Developer; fi
SDK="${FXPLUG_SDK:-$LOCAL/SDKs/FxPlug.sdk}"
FRAMEWORKS="${FXPLUG_FRAMEWORKS:-$LOCAL/Frameworks}"
mkdir -p "$ROOT/build/tests"
xcrun clang++ -std=c++17 -O2 -fobjc-arc -F"$SDK/Library/Frameworks" \
    "$ROOT/tests/FxPlugAdapterTests.mm" "$ROOT/plugin/CFClearFlicker.mm" "$ROOT/core/Deflicker.cpp" \
    -framework FxPlug -framework PluginManager -framework Cocoa -framework CoreImage \
    -framework CoreGraphics -framework CoreMedia -framework CoreVideo -framework IOSurface \
    -Wl,-rpath,"$FRAMEWORKS" -o "$ROOT/build/tests/adapter_tests"
"$ROOT/build/tests/adapter_tests"

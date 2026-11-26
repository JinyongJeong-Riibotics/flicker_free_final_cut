#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LOCAL_DEVELOPER="$ROOT/vendor-downloads/fxplug-4.3.6/FxPlugSDK.pkg/Payload/Library/Developer"
DEVELOPER=/Library/Developer
if [[ -d "$LOCAL_DEVELOPER/SDKs/FxPlug.sdk" ]]; then DEVELOPER="$LOCAL_DEVELOPER"; fi
SDK="${FXPLUG_SDK:-$DEVELOPER/SDKs/FxPlug.sdk}"
FRAMEWORKS="${FXPLUG_FRAMEWORKS:-$DEVELOPER/Frameworks}"
IDENTITY="${CODE_SIGN_IDENTITY:--}"
if [[ ! -f "$SDK/Library/Frameworks/FxPlug.framework/Headers/FxPlugSDK.h" ]]; then
    echo 'FxPlug SDK headers are missing. Install the official Apple FxPlug 4 SDK.' >&2
    echo 'Set FXPLUG_SDK and FXPLUG_FRAMEWORKS for a nonstandard installation.' >&2
    echo 'https://developer.apple.com/download/all/?q=FxPlug' >&2
    exit 2
fi
for framework in FxPlug PluginManager; do
    if [[ ! -d "$FRAMEWORKS/$framework.framework" ]]; then
        echo "Missing SDK runtime framework: $FRAMEWORKS/$framework.framework" >&2; exit 2
    fi
done
if [[ ! -f "$ROOT/plugin/CFClearFlicker.mm" || ! -f "$ROOT/plugin/main.m" ]]; then
    echo 'FxPlug adapter source is missing.' >&2; exit 2
fi
OUT="$ROOT/build/plugin"
APP="$OUT/Clear Flicker.app"
EXT="$APP/Contents/PlugIns/ClearFlicker.pluginkit"
mkdir -p "$OUT"
python3 "$ROOT/scripts/make_metadata.py" "$OUT"
MACSDK="$(xcrun --sdk macosx --show-sdk-path)"
COMMON=(-isysroot "$MACSDK" -mmacosx-version-min=13.0 -arch arm64 -arch x86_64 -O2 -fobjc-arc)
xcrun clang "${COMMON[@]}" "$ROOT/resources/WrapperMain.m" -framework Cocoa -o "$APP/Contents/MacOS/ClearFlickerApp"
xcrun clang "${COMMON[@]}" -F"$SDK/Library/Frameworks" -F"$FRAMEWORKS" -c "$ROOT/plugin/main.m" -o "$OUT/main.o"
xcrun clang++ "${COMMON[@]}" -std=c++17 -I"$ROOT/core" \
    -F"$SDK/Library/Frameworks" -F"$FRAMEWORKS" \
    "$ROOT/plugin/CFClearFlicker.mm" "$ROOT/core/Deflicker.cpp" "$OUT/main.o" \
    -framework FxPlug -framework PluginManager -framework Cocoa -framework CoreMedia \
    -framework CoreImage -framework CoreGraphics -framework CoreVideo -framework IOSurface -framework Metal \
    -Wl,-rpath,@loader_path/../Frameworks -o "$EXT/Contents/MacOS/ClearFlicker"
mkdir -p "$EXT/Contents/Frameworks"
for framework in FxPlug PluginManager; do
    ditto "$FRAMEWORKS/$framework.framework" "$EXT/Contents/Frameworks/$framework.framework"
    codesign --force --sign "$IDENTITY" "$EXT/Contents/Frameworks/$framework.framework"
done
codesign --force --sign "$IDENTITY" --entitlements "$ROOT/resources/plugin.entitlements" "$EXT"
codesign --force --sign "$IDENTITY" "$APP"
codesign --verify --deep --strict "$APP"
echo "Built: $APP"
echo 'Host render validation is still required before distribution.'

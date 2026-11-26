#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/build/plugin/Clear Flicker.app"
TEMPLATE="$ROOT/resources/Clear Flicker.moef"
if [[ ! -x "$APP/Contents/PlugIns/ClearFlicker.pluginkit/Contents/MacOS/ClearFlicker" ]]; then
    echo 'No built FxPlug service. Run scripts/build_plugin.sh first.' >&2; exit 2
fi
if [[ ! -f "$TEMPLATE" ]]; then echo 'Motion template missing.' >&2; exit 2; fi
codesign --verify --deep --strict "$APP"
STAGE="$(mktemp -d "$ROOT/build/package.XXXXXX")"
trap 'rm -rf "$STAGE"' EXIT
mkdir -p "$STAGE/Applications/Clear Flicker"
EFFECT="$STAGE/Library/Application Support/Final Cut Pro/Templates.localized/Effects.localized/Clear Flicker/Clear Flicker"
mkdir -p "$EFFECT" "$ROOT/dist"
ditto "$APP" "$STAGE/Applications/Clear Flicker/Clear Flicker.app"
cp "$TEMPLATE" "$EFFECT/Clear Flicker.moef"
cp "$ROOT/resources/small.png" "$ROOT/resources/large.png" "$EFFECT/"
pkgbuild --analyze --root "$STAGE" "$STAGE/../components.plist"
python3 - "$STAGE/../components.plist" <<'PY'
import plistlib,sys
p=sys.argv[1]
with open(p,'rb') as f: data=plistlib.load(f)
def disable_relocation(value):
    if isinstance(value,dict):
        if 'BundleIsRelocatable' in value: value['BundleIsRelocatable']=False
        for child in value.values(): disable_relocation(child)
    elif isinstance(value,list):
        for child in value: disable_relocation(child)
disable_relocation(data)
with open(p,'wb') as f: plistlib.dump(data,f)
PY
pkgbuild --root "$STAGE" --identifier com.local.clearflicker.installer \
    --component-plist "$STAGE/../components.plist" \
    --version 0.1.0 --install-location / "$ROOT/dist/ClearFlicker-0.1.0.pkg"
echo 'Created a local development installer (not Developer ID signed or notarized).'
echo "$ROOT/dist/ClearFlicker-0.1.0.pkg"

#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
EFFECT="$HOME/Movies/Motion Templates.localized/Effects.localized/Clear Flicker/Clear Flicker"
if [[ ! -d "$EFFECT" ]]; then echo 'No user template to migrate.'; exit 0; fi
if ! cmp -s "$ROOT/resources/Clear Flicker.moef" "$EFFECT/Clear Flicker.moef"; then
    echo 'User template differs from this project; leaving it untouched.' >&2; exit 2
fi
BACKUP="$ROOT/build/template-backup-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$BACKUP"
mv "$EFFECT" "$BACKUP/"
echo "User template backed up to: $BACKUP"
echo 'Install dist/ClearFlicker-0.1.0.pkg, then reopen Final Cut Pro.'

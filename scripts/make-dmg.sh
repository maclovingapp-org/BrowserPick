#!/bin/bash
# Packages BrowserPick.app into a drag-to-install DMG with a background and Applications link.
#   scripts/make-dmg.sh <BrowserPick.app> <output.dmg> [--with-readme]
set -euo pipefail
cd "$(dirname "$0")/.."
APP=${1:?app path}; OUT=${2:?output dmg}; README_FLAG=${3:-}
VENV=build/tools/venv
if [ ! -x "$VENV/bin/dmgbuild" ]; then
  python3 -m venv "$VENV" && "$VENV/bin/pip" install -q dmgbuild
fi
BG=build/dmg-background.png
swift scripts/make-dmg-background.swift "$BG" >/dev/null
DEFINES=(-D "app=$APP" -D "background=$BG")
if [ "$README_FLAG" = "--with-readme" ]; then
  DEFINES+=(-D "readme=$PWD/Install/READ-ME-FIRST.html")
fi
rm -f "$OUT"
"$VENV/bin/dmgbuild" -s scripts/dmg-settings.py "${DEFINES[@]}" "BrowserPick" "$OUT"
# Sign the disk image with the same identity as the app (skipped for ad-hoc).
IDENTITY=$(sed -nE 's/^CODE_SIGN_IDENTITY = (.*)$/\1/p' Config/Signing.xcconfig 2>/dev/null || echo "-")
if [ -n "$IDENTITY" ] && [ "$IDENTITY" != "-" ]; then
  codesign --force --sign "$IDENTITY" --timestamp "$OUT"
fi
echo "✓ $OUT"

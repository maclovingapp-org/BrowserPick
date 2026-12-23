#!/bin/bash
# Dev helper: screenshots every Settings pane of the Debug build (isolated -uiTesting data).
#   scripts/snap-settings.sh <output-dir> [pane ...]
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=${1:?output dir}; shift || true
PANES=${*:-general browsers rules cleaning shortcuts privacy history updates}
APP=build/DerivedData/Build/Products/Debug/BrowserPick.app/Contents/MacOS/BrowserPick
mkdir -p "$OUT"
for pane in $PANES; do
  pkill -x BrowserPick 2>/dev/null || true; sleep 0.5
  "$APP" -uiTesting -skipOnboarding -showSettings -settingsPane "$pane" >/dev/null 2>&1 &
  sleep 3
  WID=$(swift -e 'import CoreGraphics; let l = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as! [[String:Any]]; for w in l where (w["kCGWindowOwnerName"] as? String) == "BrowserPick" && (w["kCGWindowLayer"] as? Int) == 0 { print(w["kCGWindowNumber"]!); break }')
  screencapture -x -o -l "$WID" "$OUT/$pane.png"
done
pkill -x BrowserPick 2>/dev/null || true

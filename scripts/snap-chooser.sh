#!/bin/bash
# Dev helper: renders the chooser of the Debug build off-screen (never visible, never key) and saves a
# PNG per state and appearance. Leaves any other running BrowserPick alone.
#   scripts/snap-chooser.sh <output-dir> [state ...]   states: default remember options shortcuts cleaned
set -uo pipefail
cd "$(dirname "$0")/.."
OUT=${1:?output dir}; shift || true
STATES=${*:-default remember options shortcuts cleaned}
APP=build/DerivedData/Build/Products/Debug/BrowserPick.app/Contents/MacOS/BrowserPick
mkdir -p "$OUT"
for appearance in Light Dark; do
  for state in $STATES; do
    LOG=$(mktemp)
    "$APP" -uiTesting -skipOnboarding -showMenuBarIcon NO -AppleInterfaceStyle "$appearance" -snapshotDark "$([ "$appearance" = Dark ] && echo YES || echo NO)" ${SNAP_EXTRA:-} \
      -snapshotChooser "$state" -snapshotOffscreen YES >"$LOG" 2>/dev/null &
    PID=$!
    WID=""
    for _ in $(seq 1 50); do
      WID=$(sed -n 's/^SNAPSHOT_WINDOW //p' "$LOG")
      [ -n "$WID" ] && break
      sleep 0.2
    done
    sleep 0.8
    if [ -n "$WID" ]; then
      screencapture -x -l "$WID" "$OUT/chooser-$state-$(echo "$appearance" | tr '[:upper:]' '[:lower:]').png"
    else
      echo "no window for $state ($appearance)" >&2
    fi
    kill "$PID" 2>/dev/null || true
    wait "$PID" 2>/dev/null || true
    rm -f "$LOG"
  done
done

#!/bin/bash
# Builds Release, installs to /Applications/BrowserPick.app (quitting any running copy),
# registers with LaunchServices and launches it.
#   scripts/install-local.sh [--no-launch]
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT=$PWD
DERIVED="$ROOT/build/DerivedData"
DEST=/Applications/BrowserPick.app
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister

KIND=$(scripts/detect-signing.sh)
echo "▸ Signing: $KIND"
command -v xcodegen >/dev/null && xcodegen generate --quiet

echo "▸ Building Release…"
xcodebuild -project BrowserPick.xcodeproj -scheme BrowserPick -configuration Release \
  -derivedDataPath "$DERIVED" -destination 'platform=macOS,arch=arm64' build -quiet
APP="$DERIVED/Build/Products/Release/BrowserPick.app"
codesign --verify --deep --strict "$APP"

echo "▸ Installing to ${DEST}…"
if pgrep -xq BrowserPick; then
  osascript -e 'tell application id "com.macloving.browserpick" to quit' >/dev/null 2>&1 || true
  for _ in 1 2 3 4 5 6 7 8 9 10; do pgrep -xq BrowserPick || break; sleep 0.3; done
  pkill -x BrowserPick 2>/dev/null || true
fi
# Unregister every other copy (build folders, mounted or ejected DMGs) so links and
# "Default web browser" always resolve to the installed app.
"$LSREGISTER" -dump 2>/dev/null | sed -nE 's/^path: +(.*BrowserPick\.app) \(0x[0-9a-f]+\)$/\1/p' | sort -u |
  while IFS= read -r stale; do
    [ "$stale" = "$DEST" ] || "$LSREGISTER" -u "$stale" >/dev/null 2>&1 || true
  done
rm -rf "$DEST"
ditto "$APP" "$DEST"
"$LSREGISTER" -f -R "$DEST"

if [ "${1:-}" != "--no-launch" ]; then
  echo "▸ Launching…"
  open "$DEST"
fi
echo "✓ Installed $(defaults read "$DEST/Contents/Info" CFBundleShortVersionString) ($(defaults read "$DEST/Contents/Info" CFBundleVersion)) — signed: $KIND"

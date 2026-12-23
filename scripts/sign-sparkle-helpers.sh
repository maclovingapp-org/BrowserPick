#!/bin/bash
# Xcode build phase: re-sign Sparkle's nested helpers with BrowserPick's identity, as Sparkle's
# sandboxing guide requires. Runs after "Embed Frameworks" and before Xcode seals the app.
set -euo pipefail
IDENTITY="${EXPANDED_CODE_SIGN_IDENTITY:--}"
[ -n "$IDENTITY" ] || IDENTITY="-"
# Notarization needs secure timestamps; the release build asks for them with OTHER_CODE_SIGN_FLAGS.
TIMESTAMP=--timestamp=none
[[ " ${OTHER_CODE_SIGN_FLAGS:-} " == *" --timestamp "* ]] && TIMESTAMP=--timestamp
SPARKLE="${TARGET_BUILD_DIR}/${FRAMEWORKS_FOLDER_PATH}/Sparkle.framework/Versions/B"
[ -d "$SPARKLE" ] || exit 0
# Sparkle ships universal; BrowserPick is Apple silicon only, so drop the other slices (re-signed below).
ARCH="${ARCHS%% *}"
find "$SPARKLE/" -type f -perm -111 | while read -r binary; do
    archs=$(/usr/bin/lipo -archs "$binary" 2>/dev/null) || continue
    [ "$archs" = "$ARCH" ] || /usr/bin/lipo -thin "$ARCH" "$binary" -output "$binary"
done
sign() { /usr/bin/codesign --force --sign "$IDENTITY" --options runtime $TIMESTAMP "$@"; }
sign "$SPARKLE/XPCServices/Installer.xpc"
sign --preserve-metadata=entitlements "$SPARKLE/XPCServices/Downloader.xpc"
sign "$SPARKLE/Autoupdate"
sign "$SPARKLE/Updater.app"
sign "$SPARKLE/../../"

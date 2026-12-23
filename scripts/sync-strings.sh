#!/bin/bash
# Refreshes BrowserPick/Resources/Localizable.xcstrings from the strings the compiler extracted
# during the last Debug build (Xcode's editor does this automatically; command-line builds don't).
set -euo pipefail
cd "$(dirname "$0")/.."
ARGS=()
while IFS= read -r file; do ARGS+=(--stringsdata "$file"); done < <(
  find build/DerivedData/Build/Intermediates.noindex/BrowserPick.build/Debug/BrowserPick.build -name "*.stringsdata")
[ ${#ARGS[@]} -gt 0 ] || { echo "Build Debug first." >&2; exit 1; }
xcrun xcstringstool sync BrowserPick/Resources/Localizable.xcstrings "${ARGS[@]}"

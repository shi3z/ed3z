#!/bin/bash
# ed3z installer: clones, builds and installs ed3z.app into /Applications
set -euo pipefail
command -v swiftc >/dev/null || { echo "swiftc not found. Run: xcode-select --install"; exit 1; }
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
git clone --depth 1 https://github.com/shi3z/ed3z.git "$TMP/src"
(cd "$TMP/src" && ./build.sh)
DEST=/Applications
[ -w "$DEST" ] || DEST="$HOME/Applications"
mkdir -p "$DEST"
rm -rf "$DEST/ed3z.app"
cp -R "$TMP/src/ed3z.app" "$DEST/ed3z.app"
echo "Installed: $DEST/ed3z.app"
open "$DEST/ed3z.app"

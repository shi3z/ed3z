#!/bin/bash
# Ed installer: clones, builds and installs Ed.app into /Applications
set -euo pipefail
command -v swiftc >/dev/null || { echo "swiftc not found. Run: xcode-select --install"; exit 1; }
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
git clone --depth 1 https://github.com/shi3z/Ed.git "$TMP/Ed"
(cd "$TMP/Ed" && ./build.sh)
DEST=/Applications
[ -w "$DEST" ] || DEST="$HOME/Applications"
mkdir -p "$DEST"
rm -rf "$DEST/Ed.app"
cp -R "$TMP/Ed/Ed.app" "$DEST/Ed.app"
echo "Installed: $DEST/Ed.app"
open "$DEST/Ed.app"

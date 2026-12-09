#!/bin/bash
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
VERSION=${1:-$(cat "$ROOT/VERSION")}
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || exit 1
DIST=${DIST_DIR:-"$ROOT/dist"}
PKG="$DIST/muCus-$VERSION-universal.pkg"
TMP=$(mktemp -d)
trap 'rm -r "$TMP"' EXIT
(cd "$DIST" && shasum -a 256 -c SHA256SUMS.txt)
pkgutil --expand-full "$PKG" "$TMP/expanded"
ditto -x -k "$DIST/muCus-$VERSION-universal.zip" "$TMP/zip"
APP="$TMP/zip/muCus.app"
plutil -lint "$APP/Contents/Info.plist"
codesign --verify --strict --verbose=2 "$APP"
ARCHS=$(lipo -archs "$APP/Contents/MacOS/muCus")
[[ " $ARCHS " == *' arm64 '* && " $ARCHS " == *' x86_64 '* ]]
python3 "$ROOT/tests/verify_bundle.py" "$APP" "$TMP/expanded" "$APP/Contents/Resources/muCus.icns" "$VERSION"
echo 'Bundle, payload, icon, installer metadata and checksums verified.'

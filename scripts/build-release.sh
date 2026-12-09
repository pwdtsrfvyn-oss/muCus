#!/bin/bash
# Build locally or on a macOS CI runner. No publishing and no installation.
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
ROOT=$(cd "$(dirname "$0")/.." && pwd)
VERSION=${VERSION:-$(cat "$ROOT/VERSION")}
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo 'VERSION must be X.Y.Z' >&2; exit 1; }
[[ $(uname -s) == Darwin ]] || { echo 'macOS is required.' >&2; exit 1; }
for tool in swiftc sips pkgbuild productbuild codesign lipo ditto python3; do command -v "$tool" >/dev/null; done
# Stage signed bundles outside cloud-synced project directories: File Provider
# can otherwise add FinderInfo while codesign is sealing the bundle.
BUILD=$(mktemp -d "${TMPDIR:-/private/tmp}/mucus-release.XXXXXX")
cleanup() {
  result=$?
  # Always remove staging, even if a full disk prevents saving diagnostics.
  set +e
  if [[ $result != 0 ]]; then
    mkdir -p "$ROOT/build/notary-logs-$VERSION"
    for log in "$BUILD"/notary-*.json; do
      [[ ! -f "$log" ]] || cp "$log" "$ROOT/build/notary-logs-$VERSION/"
    done
  fi
  rm -r "$BUILD"
  return "$result"
}
trap cleanup EXIT
FINAL_DIST="$ROOT/dist"
DIST="$BUILD/dist"
# Refuse to overwrite symlinks. Only remove this script's private build directory.
[[ ! -L "$ROOT/build" && ! -L "$BUILD" && ! -L "$FINAL_DIST" ]] || { echo 'Refusing symlinked output directories' >&2; exit 1; }
mkdir -p "$ROOT/build" "$DIST" "$FINAL_DIST"
mkdir -p "$BUILD/root/Applications" "$BUILD/icon.iconset" "$BUILD/resources"
APP="$BUILD/root/Applications/muCus.app"
APP_IDENTITY=${DEVELOPER_ID_APPLICATION:-${APP_SIGN_ID:-}}
PKG_IDENTITY=${DEVELOPER_ID_INSTALLER:-${INSTALLER_SIGN_ID:-}}
NOTARY_PROFILE=${NOTARY_PROFILE:-}
notary_args=(--keychain-profile "$NOTARY_PROFILE")
if [[ -n ${NOTARY_KEYCHAIN:-} ]]; then notary_args+=(--keychain "$NOTARY_KEYCHAIN"); fi
# Auto-detect only unambiguous identities; explicit selections take precedence.
if [[ -z "$APP_IDENTITY" ]]; then
  identities=$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application:.*\)"/\1/p')
  if [[ -n "$identities" && $(printf '%s\n' "$identities" | wc -l | tr -d ' ') == 1 ]]; then APP_IDENTITY="$identities"; fi
fi
if [[ -z "$PKG_IDENTITY" ]]; then
  identities=$(security find-identity -v | sed -n 's/.*"\(Developer ID Installer:.*\)"/\1/p')
  if [[ -n "$identities" && $(printf '%s\n' "$identities" | wc -l | tr -d ' ') == 1 ]]; then PKG_IDENTITY="$identities"; fi
fi
if [[ -n "$NOTARY_PROFILE" && ( -z "$APP_IDENTITY" || -z "$PKG_IDENTITY" ) ]]; then
  echo 'Notarization requires both Developer ID identities.' >&2; exit 1
fi
if [[ ${REQUIRE_SIGNING:-0} == 1 && ( -z "$APP_IDENTITY" || -z "$PKG_IDENTITY" || -z "$NOTARY_PROFILE" ) ]]; then
  echo 'REQUIRE_SIGNING needs both Developer ID identities and NOTARY_PROFILE.' >&2; exit 1
fi
for size in 16 32 128 256 512; do
  sips -z "$size" "$size" "$ROOT/Resources/muCus.png" --out "$BUILD/icon.iconset/icon_${size}x${size}.png" >/dev/null
  double=$((size * 2))
  sips -z "$double" "$double" "$ROOT/Resources/muCus.png" --out "$BUILD/icon.iconset/icon_${size}x${size}@2x.png" >/dev/null
done
python3 "$ROOT/scripts/create_icns.py" "$BUILD/icon.iconset" "$BUILD/muCus.icns"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
COMPILE_STATUS='Compiled from source'
if [[ -n ${PREBUILT_APP_ZIP:-} ]]; then
  # Version-only/resource-only rebuilds may reuse a local verified executable.
  # Reject stale application sources before copying any code into the new app.
  # Materialize cloud-backed inputs into private local staging before ditto.
  python3 - "$PREBUILT_APP_ZIP" "$BUILD/prebuilt.zip" <<'COPYINPUT'
import shutil,sys
with open(sys.argv[1],'rb') as source, open(sys.argv[2],'wb') as target:
    shutil.copyfileobj(source,target)
COPYINPUT
  ditto -x -k "$BUILD/prebuilt.zip" "$BUILD/prebuilt"
  CACHED_APP="$BUILD/prebuilt/muCus.app"
  codesign --verify --strict "$CACHED_APP"
  python3 - "$ROOT" "$CACHED_APP" <<'CACHECHECK'
import hashlib,pathlib,plistlib,sys
root,cached=map(pathlib.Path,sys.argv[1:])
info=plistlib.loads((cached/'Contents/Info.plist').read_bytes())
source=b''.join(p.read_bytes() for p in sorted((root/'Sources').glob('*.swift')))
if info.get('MuCusBuildRevision') != hashlib.sha256(source).hexdigest()[:12] or info.get('CFBundleIdentifier') != 'org.mucus.utility':
    raise SystemExit('Cached executable does not match current application source')
CACHECHECK
  cp -X "$CACHED_APP/Contents/MacOS/muCus" "$APP/Contents/MacOS/muCus"
  COMPILE_STATUS='Reused verified universal executable; application source fingerprint matched'
else
  # Compile local copies so File Provider metadata updates cannot interrupt Swift.
  mkdir "$BUILD/Sources"
  cp -X "$ROOT/Sources/"*.swift "$BUILD/Sources/"
  for arch in arm64 x86_64; do
    xcrun swiftc -O -parse-as-library -module-cache-path "$ROOT/build/release-$VERSION/module-cache" -target "$arch-apple-macos13.0" "$BUILD/Sources/"*.swift -o "$BUILD/muCus-$arch"
  done
  diff -qr "$ROOT/Sources" "$BUILD/Sources"
  lipo -create "$BUILD/muCus-arm64" "$BUILD/muCus-x86_64" -output "$APP/Contents/MacOS/muCus"
fi
cp "$BUILD/muCus.icns" "$APP/Contents/Resources/muCus.icns"
cp -X "$ROOT/Resources/muCus.png" "$APP/Contents/Resources/muCus.png"
cp "$ROOT/LICENSE" "$ROOT/ACKNOWLEDGMENTS.md" "$ROOT/LICENSE-STATUS.md" "$APP/Contents/Resources/"
python3 - "$ROOT" "$APP" "$VERSION" <<'PY'
import hashlib, pathlib, plistlib, sys
root, app, version = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2]), sys.argv[3]
p=app/'Contents/Info.plist'
info=plistlib.loads((root/'packaging/Info.plist').read_bytes())
info['CFBundleVersion']=info['CFBundleShortVersionString']=version
source = b''.join(path.read_bytes() for path in sorted((root/'Sources').glob('*.swift')))
revision = hashlib.sha256(source).hexdigest()[:12]
info['MuCusBuildRevision'] = revision
p.write_bytes(plistlib.dumps(info))
(app/'Contents/Resources/Credits.rtf').write_text(r'{\rtf1\ansi muCus source build ' + revision + r'\par Licensed under the MIT License.}')
PY
plutil -lint "$APP/Contents/Info.plist"
ARCHS=$(lipo -archs "$APP/Contents/MacOS/muCus")
[[ " $ARCHS " == *' arm64 '* && " $ARCHS " == *' x86_64 '* ]] || { echo "Not universal: $ARCHS" >&2; exit 1; }
LABEL="muCus-$VERSION-universal"
# Downloads/Finder metadata must not enter a signed application bundle.
xattr -cr "$APP"
APP_STATUS='ad-hoc (no Developer ID identity available)'
if [[ -n "$APP_IDENTITY" ]]; then
  [[ "$APP_IDENTITY" == 'Developer ID Application:'* ]] || { echo 'Expected Developer ID Application identity' >&2; exit 1; }
  codesign --force --options runtime --timestamp --sign "$APP_IDENTITY" "$APP"
  APP_STATUS="Developer ID signed: $APP_IDENTITY"
else
  codesign --force --options runtime --sign - "$APP"
fi
codesign --verify --strict --verbose=2 "$APP"
NOTARY_STATUS='not submitted (no notarization profile configured)'
if [[ -n "$NOTARY_PROFILE" ]]; then
  ditto -c -k --sequesterRsrc --keepParent "$APP" "$BUILD/notary-app.zip"
  xcrun notarytool submit "$BUILD/notary-app.zip" "${notary_args[@]}" --wait --output-format json > "$BUILD/notary-app.json"
  python3 -c 'import json,sys; assert json.load(open(sys.argv[1]))["status"] == "Accepted"' "$BUILD/notary-app.json"
  xcrun stapler staple "$APP"
  xcrun stapler validate "$APP"
fi
pkgbuild --analyze --root "$BUILD/root" "$BUILD/components.plist"
python3 - "$BUILD/components.plist" <<'PY'
import plistlib,sys
p=sys.argv[1]; data=plistlib.load(open(p,'rb'))
for bundle in data:
    bundle.update(BundleIsRelocatable=False, BundleIsVersionChecked=True, BundleOverwriteAction='upgrade')
plistlib.dump(data,open(p,'wb'))
PY
pkgbuild --root "$BUILD/root" --component-plist "$BUILD/components.plist" --install-location / --identifier org.mucus.utility.pkg --version "$VERSION" --ownership recommended "$BUILD/muCus-component.pkg"
cp "$ROOT"/packaging/*.html "$BUILD/resources/"
xcrun clang -fobjc-arc -fno-modules "$ROOT/scripts/create-installer-welcome.m" -framework AppKit -framework Foundation -o "$BUILD/create-installer-welcome"
"$BUILD/create-installer-welcome" "$ROOT/Resources/muCus.png" "$BUILD/resources/welcome.rtfd"
python3 - "$ROOT" "$BUILD" "$VERSION" <<'PY'
import pathlib,sys
root,build,version=pathlib.Path(sys.argv[1]),pathlib.Path(sys.argv[2]),sys.argv[3]
x=(root/'packaging/Distribution.xml').read_text().replace('@VERSION@',version)
(build/'Distribution.xml').write_text(x)
PY
PKG_STATUS='unsigned (no Developer ID Installer identity available)'
if [[ -n "$PKG_IDENTITY" ]]; then
  [[ "$PKG_IDENTITY" == 'Developer ID Installer:'* ]] || { echo 'Expected Developer ID Installer identity' >&2; exit 1; }
  PKG_STATUS="Developer ID signed: $PKG_IDENTITY"
fi
if [[ -n "$PKG_IDENTITY" ]]; then
  productbuild --distribution "$BUILD/Distribution.xml" --resources "$BUILD/resources" --package-path "$BUILD" --sign "$PKG_IDENTITY" --timestamp "$DIST/$LABEL.pkg"
else
  productbuild --distribution "$BUILD/Distribution.xml" --resources "$BUILD/resources" --package-path "$BUILD" "$DIST/$LABEL.pkg"
fi
if [[ -n "$NOTARY_PROFILE" ]]; then
  xcrun notarytool submit "$DIST/$LABEL.pkg" "${notary_args[@]}" --wait --output-format json > "$BUILD/notary-pkg.json"
  python3 -c 'import json,sys; assert json.load(open(sys.argv[1]))["status"] == "Accepted"' "$BUILD/notary-pkg.json"
  xcrun stapler staple "$DIST/$LABEL.pkg"
  xcrun stapler validate "$DIST/$LABEL.pkg"
  NOTARY_STATUS='Accepted; app and installer stapled and validated'
fi
ditto -c -k --sequesterRsrc --keepParent "$APP" "$DIST/$LABEL.zip"
(cd "$DIST" && shasum -a 256 "$LABEL.pkg" "$LABEL.zip" > SHA256SUMS.txt)
printf 'Version: %s\nArchitectures: %s\nCompilation: %s\nApplication: %s\nInstaller: %s\nNotarization: %s\n' "$VERSION" "$ARCHS" "$COMPILE_STATUS" "$APP_STATUS" "$PKG_STATUS" "$NOTARY_STATUS" > "$DIST/BUILD-STATUS.txt"
DIST_DIR="$DIST" "$ROOT/scripts/verify-release.sh" "$VERSION"
# Publish only verified outputs; replace each file with a same-filesystem rename.
for name in "$LABEL.pkg" "$LABEL.zip" BUILD-STATUS.txt SHA256SUMS.txt; do
  temporary=$(mktemp "$FINAL_DIST/.release.XXXXXX")
  cp "$DIST/$name" "$temporary"
  chmod 644 "$temporary"
  mv -f "$temporary" "$FINAL_DIST/$name"
done
cat "$DIST/BUILD-STATUS.txt"

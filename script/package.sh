#!/usr/bin/env bash
# Build local packages, or verify and wrap an existing notarized Xcode export.
set -Eeuo pipefail
trap 'echo "Release packaging failed on line $LINENO" >&2' ERR

INVOKED_FROM="$PWD"
cd "$(dirname "$0")/.."
ROOT="$(pwd -P)"
APP="$ROOT/dist/Rove.app"
# Only attach and detach our own mount, even with an older installer open.
MOUNT="/Volumes/RovePackaging-$(uuidgen)"
[[ ! -e "$MOUNT" && ! -L "$MOUNT" ]]
usage() { echo "usage: $0 [--skip-build | --notarized-zip /path/to/Rove.app]" >&2; exit 2; }
zip_only=no
if [[ "${1:-}" == --notarized-zip ]]; then
  [[ $# == 2 && -n "$2" ]] || usage
  APP="${2%/}"
  if [[ "$APP" != /* ]]; then APP="$INVOKED_FROM/$APP"; fi
  [[ -d "$APP" && ! -L "$APP" && "$(basename "$APP")" == Rove.app ]] || usage
  APP="$(cd "$APP" && pwd -P)"
  zip_only=yes
elif [[ $# -gt 1 ]]; then
  usage
elif [[ -n "${ROVE_NOTARY_PROFILE:-}" && -z "${ROVE_SIGN_IDENTITY:-}" ]]; then
  echo "Set ROVE_SIGN_IDENTITY to a Developer ID Application identity for notarization." >&2
  exit 2
fi
case "${1:-}" in
  --notarized-zip) ;; # No signing or upload. Preserve the existing Apple ticket.
  "") ROVE_UNIVERSAL=1 ./script/build_and_run.sh --build-only ;;
  --skip-build)
    if [[ -n "${ROVE_SIGN_IDENTITY:-}" ]]; then
      signature="$(codesign -dv "$APP" 2>&1)"
      if [[ "$signature" == *"Signature=adhoc"* ]]; then
        echo "The existing app is ad hoc signed. Run ./script/package.sh to rebuild with the requested identity." >&2
        exit 2
      fi
    fi
    ;;
  *) usage ;;
esac
VERSION="$(plutil -extract CFBundleShortVersionString raw -o - "$APP/Contents/Info.plist")"
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
BUILD="$(plutil -extract CFBundleVersion raw -o - "$APP/Contents/Info.plist")"
[[ "$BUILD" =~ ^[0-9]+$ ]]
prerelease() {
  local channel
  if channel="$(plutil -extract RovePrerelease raw -o - "$1" 2>/dev/null)"; then
    [[ "$channel" =~ ^[a-z]+(\.[0-9]+)?$ ]] || return 1
    printf '%s' "$channel"
  fi
}
CHANNEL="$(prerelease "$APP/Contents/Info.plist")"
if [[ "$zip_only" == yes ]]; then
  [[ "$(plutil -extract CFBundleVersion raw -o - Resources/Info.plist)" == "$BUILD" &&
     "$(plutil -extract CFBundleShortVersionString raw -o - Resources/Info.plist)" == "$VERSION" &&
     "$(prerelease Resources/Info.plist)" == "$CHANNEL" ]] || {
    echo "The Xcode export and source version must match." >&2; exit 2
  }
fi
# Finder resolves the background alias by volume name. Reusing the same
# label can display a different build's artwork when both images are open.
VOLUME="Rove $VERSION${CHANNEL:+ $CHANNEL} ($BUILD)"
BASE="Rove-$VERSION${CHANNEL:+-$CHANNEL}-macOS"
LABEL="$VERSION${CHANNEL:+ $CHANNEL}  ·  Build $BUILD"
mkdir -p "$ROOT/.build"
WORK="$(mktemp -d "$ROOT/.build/Release.XXXXXX")"
ZIP="$WORK/$BASE.zip"
DMG="$WORK/$BASE.dmg"
mounted=no
detach_disk() {
  for i in 1 2 3 4; do
    if hdiutil detach "$MOUNT" -quiet; then mounted=no; return; fi
    sleep 1
  done
  echo "Could not eject $MOUNT" >&2
  return 1
}
cleanup() {
  if [[ "$mounted" == yes ]]; then detach_disk || return; fi
  if [[ "$WORK" == "$ROOT"/.build/Release.?????? ]]; then /bin/rm -rf -- "$WORK"; fi
}
trap cleanup EXIT
check_app() {
  codesign --verify --deep --strict --all-architectures "$1"
  xcrun lipo "$1/Contents/MacOS/Rove" -verify_arch arm64
  xcrun lipo "$1/Contents/MacOS/Rove" -verify_arch x86_64
  [[ "$(plutil -extract CFBundleIdentifier raw -o - "$1/Contents/Info.plist")" == local.rove.desktop ]]
  [[ "$(plutil -extract CFBundleShortVersionString raw -o - "$1/Contents/Info.plist")" == "$VERSION" ]]
  [[ "$(plutil -extract CFBundleVersion raw -o - "$1/Contents/Info.plist")" == "$BUILD" ]]
  [[ "$(prerelease "$1/Contents/Info.plist")" == "$CHANNEL" ]]
  [[ -f "$1/Contents/Resources/CodeIcons/Icons.plist" ]]
  [[ -s "$1/Contents/Resources/Rove.icns" ]]
  if plutil -extract CFBundleIconName raw -o - "$1/Contents/Info.plist" >/dev/null 2>&1; then
    [[ "$(plutil -extract CFBundleIconName raw -o - "$1/Contents/Info.plist")" == Rove ]]
    [[ -s "$1/Contents/Resources/Assets.car" ]]
  fi
  [[ -d "$1/Contents/Resources/GhosttyKit_GhosttyTerminal.bundle" ]]
  if LC_ALL=C grep -aFq -- "$ROOT" "$1/Contents/MacOS/Rove"; then
    echo "The binary contains the checkout path" >&2; exit 1
  fi
}
notarize() {
  xcrun notarytool submit "$1" --keychain-profile "$ROVE_NOTARY_PROFILE" --wait
  xcrun stapler staple "$2"
  xcrun stapler validate "$2"
}
echo 'Verifying application and ZIP…'
check_app "$APP"
if [[ "$zip_only" == yes ]]; then
  ./script/verify_distribution.sh "$APP"
elif [[ -n "${ROVE_NOTARY_PROFILE:-}" ]]; then
  ditto -c -k --keepParent "$APP" "$WORK/Notarize.zip"
  notarize "$WORK/Notarize.zip" "$APP"
fi
ditto -c -k --keepParent "$APP" "$ZIP"
ditto -x -k "$ZIP" "$WORK/unpacked"
check_app "$WORK/unpacked/Rove.app"
cmp "$APP/Contents/MacOS/Rove" "$WORK/unpacked/Rove.app/Contents/MacOS/Rove"
if [[ "$zip_only" == yes || -n "${ROVE_NOTARY_PROFILE:-}" ]]; then
  ./script/verify_distribution.sh "$WORK/unpacked/Rove.app"
fi
if [[ "$zip_only" == yes ]]; then
  # Never mix a new ZIP with a disk image from an older local build.
  OUT="$ROOT/dist/v$VERSION${CHANNEL:+-$CHANNEL}.$BUILD"
  [[ ! -e "$OUT" && ! -L "$OUT" ]] || { echo "Already exists: $OUT" >&2; exit 1; }
  mkdir -p "$ROOT/dist" "$WORK/public"
  mv "$ZIP" "$WORK/public/"
  (cd "$WORK/public" && shasum -a 256 "$BASE.zip" > SHA256SUMS && shasum -a 256 -c SHA256SUMS)
  mv "$WORK/public" "$OUT"
  echo "Notarized app ZIP ready in $OUT"
  exit 0
fi

if [[ "${ROVE_PLAIN_DMG:-0}" == 0 ]]; then
  python3 -m pip --disable-pip-version-check install --quiet --only-binary=:all: --no-deps \
    --target "$WORK/modules" --require-hashes -r script/installer-requirements.txt
fi
echo "Building $BASE.dmg…"
hdiutil create -size 100m -fs HFS+ -volname "$VOLUME" "$WORK/staging.dmg"
hdiutil attach -noautoopen -nobrowse -mountpoint "$MOUNT" "$WORK/staging.dmg"
mounted=yes
touch "$MOUNT/.metadata_never_index"
ditto "$APP" "$MOUNT/Rove.app"
ln -s /Applications "$MOUNT/Applications"
cp "$APP/Contents/Resources/Rove.icns" "$MOUNT/.VolumeIcon.icns"
if xcrun --find SetFile >/dev/null 2>&1; then xcrun SetFile -a C "$MOUNT"; fi
if [[ "${ROVE_PLAIN_DMG:-0}" == 0 ]]; then
  mkdir "$MOUNT/.background"
  swift script/installer_background.swift "$MOUNT/.background/background.tiff" "$LABEL"
  PYTHONPATH="$WORK/modules" python3 script/installer_layout.py "$MOUNT"
  [[ -s "$MOUNT/.DS_Store" ]]
fi
detach_disk
hdiutil convert "$WORK/staging.dmg" -format UDZO -imagekey zlib-level=9 -o "$DMG"
if [[ -n "${ROVE_SIGN_IDENTITY:-}" ]]; then
  codesign --force --timestamp --sign "$ROVE_SIGN_IDENTITY" "$DMG"
fi
if [[ -n "${ROVE_NOTARY_PROFILE:-}" ]]; then
  notarize "$DMG" "$DMG"
  ./script/verify_distribution.sh "$DMG"
fi
hdiutil verify -quiet "$DMG"
hdiutil attach -readonly -noautoopen -nobrowse -mountpoint "$MOUNT" "$DMG"
mounted=yes
check_app "$MOUNT/Rove.app"
if [[ -n "${ROVE_NOTARY_PROFILE:-}" ]]; then ./script/verify_distribution.sh "$MOUNT/Rove.app"; fi
cmp "$APP/Contents/MacOS/Rove" "$MOUNT/Rove.app/Contents/MacOS/Rove"
[[ "$(readlink "$MOUNT/Applications")" == /Applications ]]
detach_disk
(cd "$WORK" && shasum -a 256 "$BASE.zip" "$BASE.dmg" > SHA256SUMS)
mv "$ZIP" "$DMG" "$WORK/SHA256SUMS" "$ROOT/dist/"
(cd "$ROOT/dist" && shasum -a 256 -c SHA256SUMS)
if [[ -n "${ROVE_NOTARY_PROFILE:-}" ]]; then
  echo "Verified packages ready in $ROOT/dist"
else
  echo "Local packages in $ROOT/dist. This run did not verify Apple notarization." >&2
fi

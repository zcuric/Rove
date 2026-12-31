#!/usr/bin/env bash
# Read-only checks on an app or a disk image. Local builds may fail by design.
set -euo pipefail

case "$#" in
  0) artifact="$(cd "$(dirname "$0")/.." && pwd -P)/dist/Rove.app" ;;
  1) artifact="$1" ;;
  *) echo "usage: $0 [Rove.app | signed.dmg]" >&2; exit 2 ;;
esac
fail() { printf '%s\n' "$*" >&2; exit 1; }

case "$artifact" in
  *.app) [[ -d "$artifact" && -f "$artifact/Contents/Info.plist" ]] || fail "No app at $artifact"
    [[ "$(plutil -extract CFBundleIdentifier raw -o - "$artifact/Contents/Info.plist")" == local.rove.desktop ]] || fail "Expected a Rove app."
    kind=app ;;
  *.dmg) [[ -f "$artifact" ]] || fail "No disk image at $artifact"
    kind=dmg ;;
  *) echo "Pass a Rove .app or a signed .dmg. Extract ZIPs first." >&2; exit 2 ;;
esac

# A valid ad hoc signature passes codesign --verify. That does not establish
# the signing identity, secure timestamp, or notarization of a download.
check_signature() {
  local sig
  if ! sig="$(codesign -d --verbose=4 "$@" "$artifact" 2>&1)"; then
    echo "$sig" >&2
    fail "Cannot read the signature on $artifact"
  fi
  if grep -q '^Signature=adhoc' <<< "$sig"; then
    fail "Ad hoc signature on $artifact. Use Developer ID Application and notarize the public download."
  fi
  grep -q '^Authority=Developer ID Application: ' <<< "$sig" || fail "Expected a Developer ID Application signature on $artifact"
  grep -q '^Timestamp=.' <<< "$sig" || fail "Missing secure timestamp on $artifact"
  if [[ -n "${ROVE_TEAM_ID:-}" ]] && ! grep -Fxq "TeamIdentifier=$ROVE_TEAM_ID" <<< "$sig"; then
    fail "Unexpected developer team on $artifact"
  fi
  if [[ "$kind" == app ]]; then
    grep -Eq '^CodeDirectory .*flags=.*\(.*runtime.*\)' <<< "$sig" || fail "Missing hardened runtime on $artifact ($*)"
  fi
}

if [[ "$kind" == app ]]; then
  codesign --verify --deep --strict --all-architectures "$artifact"
  for arch in arm64 x86_64; do check_signature --arch "$arch"; done
  xcrun stapler validate "$artifact"
  # A restrictive export umask can hide the ticket from other Mac accounts.
  if [[ -f "$artifact/Contents/CodeResources" ]] &&
      [[ -n "$(find "$artifact/Contents/CodeResources" ! -perm -004 -print)" ]]; then
    fail "The stapled ticket is not readable by other Mac users. Export again with umask 022."
  fi
  syspolicy_check distribution "$artifact"
  spctl --assess --type execute --verbose=4 "$artifact"
else
  hdiutil verify -quiet "$artifact"
  codesign --verify --strict "$artifact"
  check_signature
  xcrun stapler validate "$artifact"
  spctl --assess --type open --context context:primary-signature --verbose=4 "$artifact"
fi
printf 'Verified %s for distribution\n' "$artifact"

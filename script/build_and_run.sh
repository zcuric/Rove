#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
ROOT="$(pwd -P)"
APP="$ROOT/dist/Rove.app"
BINARY="$APP/Contents/MacOS/Rove"
MODE="${1:-run}"
CONFIG=release
case "$MODE" in
  run|--verify|--logs|--telemetry|--build-only) ;;
  --debug) CONFIG=debug ;;
  *) echo "usage: $0 [--build-only|--verify|--debug|--logs|--telemetry]" >&2; exit 2 ;;
esac

# Match this checkout's app only. A copy in /Applications is independent.
check_bundle() {
  swift - "$APP" "$1" <<'SWIFT'
import AppKit

let bundle = URL(fileURLWithPath: CommandLine.arguments[1]).standardizedFileURL.path
let running = NSRunningApplication.runningApplications(withBundleIdentifier: "local.rove.desktop")
    .filter { $0.bundleURL?.standardizedFileURL.path == bundle }
if CommandLine.arguments[2] == "verify" {
    exit(running.isEmpty ? 1 : 0)
}
for app in running { app.terminate() }
let timeout = Date().addingTimeInterval(5)
while running.contains(where: { !$0.isTerminated }) {
    if Date() > timeout {
        fputs("Rove is still running. Finish any file operations and try again.\n", stderr)
        exit(1)
    }
    RunLoop.current.run(until: Date().addingTimeInterval(0.1))
}
SWIFT
}

BUILD=(build -c "$CONFIG" --product Rove)
if [[ "${ROVE_UNIVERSAL:-0}" == 1 ]]; then
  BUILD+=(--arch arm64 --arch x86_64)
fi
script/swift_macos.sh "${BUILD[@]}"
BIN_DIR="$(script/swift_macos.sh "${BUILD[@]}" --show-bin-path)"
STAGE="$(mktemp -d "$ROOT/.build/Bundle.XXXXXX")"
CONTENTS="$STAGE/Rove.app/Contents"
mkdir -p "$CONTENTS/MacOS" "$CONTENTS/Resources"
if [[ "$CONFIG" == release ]]; then
  # Drop local object paths and debug information before signing.
  xcrun strip -S -x -o "$CONTENTS/MacOS/Rove" "$BIN_DIR/Rove"
  chmod 755 "$CONTENTS/MacOS/Rove"
else
  install -m 755 "$BIN_DIR/Rove" "$CONTENTS/MacOS/Rove"
fi
if [[ "${ROVE_UNIVERSAL:-0}" == 1 ]]; then
  xcrun lipo "$CONTENTS/MacOS/Rove" -verify_arch arm64
  xcrun lipo "$CONTENTS/MacOS/Rove" -verify_arch x86_64
fi
install -m 644 Resources/Info.plist "$CONTENTS/Info.plist"
# Compile Icon Composer's layered artwork when a suitable Xcode is selected.
# Command Line Tools alone can still build using the original static icon.
sdk="$(xcrun --sdk macosx --show-sdk-version)"
if [[ "${sdk%%.*}" -ge 26 ]] && xcrun --find actool >/dev/null 2>&1; then
  target="$(plutil -extract LSMinimumSystemVersion raw -o - "$CONTENTS/Info.plist")"
  xcrun actool Resources/Rove.icon --app-icon Rove --platform macosx \
    --target-device mac --minimum-deployment-target "$target" \
    --warnings --notices --output-format human-readable-text \
    --output-partial-info-plist "$STAGE/Icon.plist" --compile "$CONTENTS/Resources"
  [[ -s "$CONTENTS/Resources/Assets.car" ]]
  icon="$(plutil -extract CFBundleIconName raw -o - "$STAGE/Icon.plist")"
  [[ "$icon" == Rove ]]
  plutil -insert CFBundleIconName -string "$icon" "$CONTENTS/Info.plist"
  unlink "$STAGE/Icon.plist"
fi
# Keep the hand-rendered ICNS for older macOS releases and the DMG volume.
install -m 644 Resources/Rove.icns "$CONTENTS/Resources/Rove.icns"
install -m 644 Resources/RoveFlight.png "$CONTENTS/Resources/RoveFlight.png"
ditto "$BIN_DIR/GhosttyKit_GhosttyTerminal.bundle" "$CONTENTS/Resources/GhosttyKit_GhosttyTerminal.bundle"
ditto .build/artifacts/libghostty-spm/libghostty/GhosttyKit.xcframework/macos-arm64_x86_64/Headers/Licenses "$CONTENTS/Resources/Licenses"
install -m 644 .build/checkouts/DisplayLink/LICENSE "$CONTENTS/Resources/Licenses/DisplayLink.txt"
ditto Resources/CodeIcons "$CONTENTS/Resources/CodeIcons"
if [[ -n "${ROVE_SIGN_IDENTITY:-}" ]]; then
  # The hardened runtime needs consent to send the local-session event to Rex.
  codesign --force --options runtime --timestamp --entitlements Resources/Rove.entitlements \
    --sign "$ROVE_SIGN_IDENTITY" "$STAGE/Rove.app"
else
  codesign --force --sign - --timestamp=none "$STAGE/Rove.app"
fi
codesign --verify --deep --strict "$STAGE/Rove.app"

# Only replace the previous bundle after the new one is complete and signed.
if [[ "$MODE" != --build-only ]] && pgrep -x Rove >/dev/null; then
  check_bundle quit
fi
mkdir -p "$ROOT/dist"
if [[ -d "$APP" ]]; then
  swift - "$APP" "$STAGE/Rove.app" <<'SWIFT'
import Foundation
let current = URL(fileURLWithPath: CommandLine.arguments[1])
let staged = URL(fileURLWithPath: CommandLine.arguments[2])
_ = try FileManager.default.replaceItemAt(current, withItemAt: staged, options: [.usingNewMetadataOnly])
SWIFT
else
  mv "$STAGE/Rove.app" "$APP"
fi
codesign --verify --deep --strict "$APP"
rmdir "$STAGE" 2>/dev/null || true

case "$MODE" in
  --build-only) echo "$APP" ;;
  --debug) lldb -- "$BINARY" ;;
  run) /usr/bin/open -n "$APP" ;;
  --logs|--telemetry)
    /usr/bin/open -n "$APP"
    PREDICATE='process == "Rove"'
    if [[ "$MODE" == --telemetry ]]; then PREDICATE='subsystem == "local.rove.desktop"'; fi
    /usr/bin/log stream --info --style compact --predicate "$PREDICATE"
    ;;
  --verify)
    /usr/bin/open -n "$APP"
    sleep 1
    pgrep -x Rove >/dev/null
    check_bundle verify
    echo "Running $APP"
    ;;
esac

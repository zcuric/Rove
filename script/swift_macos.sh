#!/usr/bin/env bash
set -euo pipefail

# Pass the same SDK to the Swift compiler and the clang link driver. With
# Swift 6.4, --sysroot alone can set LC_BUILD_VERSION.sdk to the deployment
# target, causing AppKit to run the application in compatibility mode.
sdk="$(xcrun --sdk macosx --show-sdk-path)"
exec swift "$@" --disable-keychain --sdk "$sdk" \
    -Xswiftc -Xclang-linker -Xswiftc -isysroot -Xswiftc -Xclang-linker -Xswiftc "$sdk"

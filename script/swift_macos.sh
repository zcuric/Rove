#!/usr/bin/env bash
set -euo pipefail

# Pass the same SDK to the Swift compiler and the clang link driver. With
# Swift 6.4, --sysroot alone can set LC_BUILD_VERSION.sdk to the deployment
# target, causing AppKit to run the application in compatibility mode.
sdk="$(xcrun --sdk macosx --show-sdk-path)"
# Construct concrete Swift type metadata directly instead of parsing each
# generic view's mangled type name at first layout. This is a compiler
# optimization only. Keep the toolchain defaults if it is unavailable.
case " $* " in
    *" -c release "*|*" --configuration release "*)
        metadata_flag="-disable-concrete-type-metadata-mangled-name-accessors"
        if xcrun swiftc -frontend -help-hidden | grep -F -- "$metadata_flag" >/dev/null; then
            set -- "$@" -Xswiftc -Xfrontend -Xswiftc "$metadata_flag"
        fi
        ;;
esac
exec swift "$@" --disable-keychain --sdk "$sdk" \
    -Xswiftc -Xclang-linker -Xswiftc -isysroot -Xswiftc -Xclang-linker -Xswiftc "$sdk"

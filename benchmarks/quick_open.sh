#!/usr/bin/env bash
# Run from a checkout on macOS with Xcode selected. See QUICK_OPEN.md.
set -euo pipefail
cd "$(dirname "$0")/.."
case "$#" in
  0) mode=matcher ;;
  1) if [[ "$1" != --ui ]]; then echo "usage: $0 [--ui]" >&2; exit 2; fi; mode=ui ;;
  *) echo "usage: $0 [--ui]" >&2; exit 2 ;;
esac
fzf="$(command -v fzf)" || { echo "Install fzf to run this comparison." >&2; exit 1; }
mkdir -p .build/QuickOpen
out="$(mktemp -d .build/QuickOpen/run-XXXXXX)"
echo "Results in $out"
"$fzf" --version
xcrun swiftc -O benchmarks/fixtures.swift -o "$out/fixtures"
"$out/fixtures" 50000

if [[ "$mode" == matcher ]]; then
    script/swift_macos.sh build -c release --target RoveCore
    bin="$(script/swift_macos.sh build -c release --show-bin-path)"
    printf 'module CRove {\n  umbrella "../../../Sources/CRove/include"\n  export *\n}\n' > "$out/module.modulemap"
    if [[ -f "$bin/RoveCore.o" && -f "$bin/CRove.o" ]]; then
        objects=("$bin/RoveCore.o" "$bin/CRove.o")
    else
        objects=("$bin"/RoveCore.build/*.o "$bin"/CRove.build/*.o)
    fi
    xcrun swiftc -O -I "$bin" -I "$bin/Modules" -Xcc -fmodule-map-file="$out/module.modulemap" \
        "${objects[@]}" benchmarks/quick_open.swift -framework CoreFoundation -o "$out/measure"
    "$out/measure" "$fzf" | tee "$out/matcher.csv"
    exit
fi

if [[ ! -x dist/Rove.app/Contents/MacOS/Rove ]]; then
    echo "Build dist/Rove.app with ./script/build_and_run.sh --build-only first." >&2
    exit 1
fi
cp benchmarks/navigation.swift "$out/main.swift"
xcrun swiftc -O -D QUICK_OPEN "$out/main.swift" benchmarks/quick_open_ui.swift -o "$out/measure"
for session in 1 2; do
    order=(rove fzf)
    if [[ "$session" == 2 ]]; then order=(fzf rove); fi
    for app in "${order[@]}"; do
        "$out/measure" "$app" 50000 20 "$fzf" | tee "$out/$session-$app.log"
    done
done
# Emit a combined file only after all four sessions finish successfully.
{
    echo "session,app,items,iteration,target,selected_ms,changed_pixels"
    for session in 1 2; do
        for app in rove fzf; do
            awk -v run="$session" '/^(rove|fzf),/ { print run "," $0 }' "$out/$session-$app.log"
        done
    done
} > "$out/visible.csv"

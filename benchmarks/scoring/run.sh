#!/usr/bin/env bash
# Optional development benchmark on Apple silicon. No added app dependencies.
set -euo pipefail
cd "$(dirname "$0")/../.."
if [[ "$(uname -ms)" != "Darwin arm64" ]]; then
    echo "This Blood static-library benchmark requires Apple silicon." >&2
    exit 1
fi
for tool in xcrun rustc blood; do
    command -v "$tool" >/dev/null || { echo "Missing benchmark tool $tool" >&2; exit 1; }
done
mkdir -p .build/Scoring
out="$(mktemp -d .build/Scoring/run-XXXXXX)"
src=benchmarks/scoring
cp "$src/package.blood" "$out/"
cp -R "$src/src" "$out/"
(
    cd "$out"
    blood build probe --release --opt 3 --emit staticlib -o libbl.a --emit-header out.h
) >&2
rustc --edition=2021 --crate-type staticlib -C opt-level=3 -C target-cpu=native \
    -C panic=abort -o "$out/librs.a" "$src/scores.rs"
xcrun clang -O3 -mcpu=native -Wall -Wextra -Wl,-dead_strip -I "$out" \
    -I Sources/CRove -I Sources/CRove/include "$src/compare.c" "$out/librs.a" "$out/libbl.a" \
    -framework CoreFoundation -o "$out/compare"
echo "Re-run the same binary with $out/compare" >&2
"$out/compare" | tee "$out/times.csv"

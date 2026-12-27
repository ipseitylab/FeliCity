#!/bin/bash
# Build two non-sandbox playtests without editing the shipped practice worlds.
set -euo pipefail
cd "$(dirname "$0")/.."
source Scripts/version.conf
mkdir -p Build .build
output="${1:-$PWD/Build/Chengwan-$version}"
files=(Commute.fel Council.fel Policy.html Policy.csv Chengwan.md Checksum.sha256)
for name in "${files[@]}"; do
    if [[ -e "$output/$name" || -L "$output/$name" ]]; then
        echo "Existing file $output/$name. Choose another output directory." >&2
        exit 1
    fi
done
work="$(mktemp -d "$PWD/.build/Commute.XXXXXX")"
trap 'rm -rf "$work"' EXIT
unset FEL_BATCH_CLOCK FEL_CACHE_DRILL FEL_QUEUE_LOG FEL_LOW_CACHE FEL_RESTART_CHECKPOINT FEL_CAPTURE_HOURS
FELICITY_COMMUTE_EXPORT="$work" swift test -c release --disable-xctest --jobs 6 --filter OperatingCityTests
bin="$(cd "$(swift build -c release --show-bin-path)" && pwd -P)"
runner="$bin/Felicity"
simulate(){
    local log="$work/$4.log"
    FEL_RESTART_CHECKPOINT="$work/$1.fel" FEL_CAPTURE_HOURS="$2" FEL_DESPAWN=0 \
        "$runner" --endurance 13 "$3" "$work/$4.fel" | tee "$log"
    grep -q '^Calendar .* • player$' "$log"
    grep -q "^Hourly audits $((24*$3)) " "$log"
    grep -q '^Restart checkpoint ' "$log"
    grep -q '^Requests .*removals 0\.$' "$log"
}
simulate Start 54,57 2 Run
FELICITY_COMMUTE_EXPORT="$work" swift test -c release --skip-build --disable-xctest --filter OperatingCityTests

# The four comparisons share the exact same starting residents, treasury,
# open orders and active trips. Never use an editable player save as input.
maps="$bin/../../Intermediates.noindex/GeneratedModuleMaps"
objects=("$bin"/ExecutableModules/Felicity-*-testable.o)
[[ "${#objects[@]}" == 1 && -r "${objects[0]}" ]]
xcrun swiftc -target arm64-apple-macosx27.0 -swift-version 6 -O -I "$bin" \
    -Xcc "-fmodule-map-file=$maps/CivicCore.modulemap" -Xcc "-fmodule-map-file=$maps/FelCodec.modulemap" \
    "${objects[0]}" "$bin"/{CivicCore,FelCodec,FelicityContracts}.o -lc++ -licucore -lz -lcompression \
    Scripts/council.swift -o "$work/council"
for bundle in Felicity_Felicity.bundle Felicity_FelicityContracts.bundle; do
    ln -s "$bin/$bundle" "$work/$bundle"
done
hours=55,56,57,58,60,63,65,66,67,70,75,78
"$work/council" prepare "$work" "$version" "$hours"
for group in 0 1 2 3; do simulate "start-$group" "$hours" 1 "trial-$group"; done
"$work/council" compare "$work" "$version" "$hours"
cp Docs/Chengwan.md "$work/"
(cd "$work" && shasum -a 256 Commute.fel Council.fel Policy.html Policy.csv Chengwan.md > Checksum.sha256)
mkdir -p "$output"
for name in "${files[@]}"; do
    cp -n "$work/$name" "$output/"
    cmp "$work/$name" "$output/$name"
done
(cd "$output" && cat Checksum.sha256 && shasum -a 256 -c Checksum.sha256)


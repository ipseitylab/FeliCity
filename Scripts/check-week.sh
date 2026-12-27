#!/bin/bash
# Generate clean, unedited test cities. Audits deliberately assume the default
# clock and the default 28/32/40 insurance plan. Never read player save folders.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
work=$(mktemp -d "$PWD/.build/week.XXXXXX")
finish_week() {
    local status=$?
    if [[ "$status" -eq 0 || ! -d "$work" || -z "$(find "$work" -name '*.fel' -print -quit)" ]]; then
        rm -rf "$work"
    else
        printf 'Retained generated checkpoints for review in %s\n' "$work" >&2
    fi
}
trap finish_week EXIT
# A product-only SwiftPM build can emit just the two object files. Refresh
# the decoder before every audit so a previous static archive cannot mask it.
swift build -c release --product felicity-check
bin="$(swift build -c release --show-bin-path)"
if [[ -r "$bin/FelicityContracts.o" && -r "$bin/FelCodec.o" ]]; then
    contracts=("$bin/FelicityContracts.o" "$bin/FelCodec.o")
else
    contracts=(-L "$bin" -lFelicityContracts)
fi
# The module loader resolves this relative to the module map.
ln -s "$PWD/Sources/FelCodec/include/FelCodec.h" "$work/FelCodec.h"
printf '%s\n' 'module FelCodec { header "FelCodec.h" export * }' >"$work/audit.modulemap"
xcrun swiftc -I "$bin" -Xcc -fmodule-map-file="$work/audit.modulemap" \
    "${contracts[@]}" -licucore -lz -lcompression -framework CryptoKit \
    -target arm64-apple-macosx27.0 Scripts/audit-week.swift -o "$work/audit"
if [[ "${1:-}" == --audit-only ]]; then
    shift
    "$work/audit" "$@"
    exit
fi
exe="${1:-Build/FeliCity-QA.app/Contents/MacOS/FeliCity}"
test -x "$exe"
example=Sources/Felicity/Resources/Examples/Southbank.fel
log=Reports/Playtest13/Acceptance
mkdir -p "$log"
unset FEL_BATCH_CLOCK FEL_RESTART_CHECKPOINT FEL_CAPTURE_HOURS FEL_CACHE_DRILL
export FEL_DESPAWN=0 FEL_QUEUE_LOG=75
for blocks in 13 42; do
    "$exe" --endurance "$blocks" 7 "$work/player-$blocks.fel" 971 | tee "$work/player-$blocks.log"
done
"$exe" --fleet-days "$work/player-southbank" 168 "$example" | tee "$work/player-southbank.log"
"$work/audit" "$example" "$work/player-southbank/Checkpoint.fel" "$work/player-southbank/ShiftEnd.fel" \
    "$work/player-13.fel" "$work/player-42.fel" | tee "$work/player-entry.log"
for blocks in 13 42; do
    "$exe" --diagnose "$work/player-$blocks.fel" 120 > "$work/replay-$blocks.log" 2>&1
    grep -E '^(Checkpoint|After |Additional street)' "$work/replay-$blocks.log"
    grep -q '^Additional street time 120 s. Removed 0\.' "$work/replay-$blocks.log"
done | tee "$work/street-replay.log"
cp "$work/street-replay.log" "$log/"
for name in 13 42 southbank entry; do
    cp "$work/player-$name.log" "$log/player-$name.log"
done

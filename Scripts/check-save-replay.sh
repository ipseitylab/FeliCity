#!/bin/bash
# Use only new files in a private folder. Each launch starts a fresh process.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
folder="$(mktemp -d "$PWD/.build/save-replay.XXXXXXXX")"
echo "Keeping replay checkpoints and logs in $folder"
unset FEL_BATCH_CLOCK FEL_RESTART_CHECKPOINT FEL_CAPTURE_HOURS FEL_CACHE_DRILL FEL_REPLAY_DIRECTORY FEL_QUEUE_LOG
export FEL_DESPAWN=0 SWIFT_DETERMINISTIC_HASHING=1
# Build the game and tests together. Switching from a product-only build
# to a test build can recompile the entire game with a different set of flags.
tests=(swift test -c release --jobs 5 --disable-xctest --no-parallel)
FEL_DISTRICT_OUTPUT="$folder" "${tests[@]}" --filter 'buildMoveInSaveAndReopen|SnapshotConsistencyTests|StagedWriteTests'
bin="$(swift build -c release --show-bin-path)"
exe="$bin/Felicity"
# Use the same contracts module as the actual game.
if [[ -r "$bin/FelicityContracts.o" && -r "$bin/FelCodec.o" ]]; then
    contracts=("$bin/FelicityContracts.o" "$bin/FelCodec.o")
else
    contracts=(-L "$bin" -lFelicityContracts)
fi
ln -s "$PWD/Sources/FelCodec/include/FelCodec.h" "$folder/FelCodec.h"
printf '%s\n' 'module FelCodec { header "FelCodec.h" export * }' > "$folder/probe.modulemap"
xcrun swiftc -I "$bin" -Xcc -fmodule-map-file="$folder/probe.modulemap" \
    "${contracts[@]}" -licucore -lz -lcompression -framework CryptoKit \
    -target arm64-apple-macosx27.0 Scripts/check-save-interruption.swift -o "$folder/check-archive"
"$folder/check-archive" | tee "$folder/interruption.log"
test -s "$folder/FirstDistrict.fel"
FEL_LIVE_WIDTH=1440 "$exe" --input-check "$folder/FirstDistrict.fel" | tee "$folder/first-district.log"
FEL_CAPTURE_HOURS=56 "$exe" --endurance 13 2 "$folder/continuous.fel" 971 | tee "$folder/continuous.log"
test -s "$folder/continuous.h56.fel"
FEL_RESTART_CHECKPOINT="$folder/continuous.h56.fel" "$exe" --endurance 13 1 "$folder/resumed.fel" 971 | tee "$folder/resumed.log"
FEL_REPLAY_DIRECTORY="$folder" "${tests[@]}" --skip-build --filter SaveReplayTests 2>&1 | tee "$folder/readback.log"
grep -q 'Restart matched at hour 80,' "$folder/readback.log"
grep -q 'Migrated Examples/' "$folder/readback.log"
grep -q 'Migrated Practice/' "$folder/readback.log"

# Interrupt the actual game serializer as well as the envelope checkpoints.
# As in assets.py, link the real testable executable and its module maps.
game=("$bin"/ExecutableModules/Felicity-*-testable.o)
if [[ "${#game[@]}" != 1 || ! -r "${game[0]}" ]]; then
    echo "Expected one testable Felicity object in $bin/ExecutableModules" >&2
    exit 1
fi
maps="$bin/../../Intermediates.noindex/GeneratedModuleMaps"
for bundle in "$bin"/Felicity_*.bundle; do ln -s "$bundle" "$folder/"; done
compile_game_probe() {
    xcrun swiftc -target arm64-apple-macosx27.0 -swift-version 6 -O -I "$bin" \
        -Xcc "-fmodule-map-file=$maps/CivicCore.modulemap" -Xcc "-fmodule-map-file=$maps/FelCodec.modulemap" \
        "${game[0]}" "$bin/CivicCore.o" "${contracts[@]}" -lc++ -licucore -lz -lcompression -framework CryptoKit \
        "$1" -o "$folder/$2"
}
compile_game_probe Scripts/check-modal-history.swift check-modal
"$folder/check-modal" --check-install | tee "$folder/modal-history.log"
compile_game_probe Scripts/check-city-interruption.swift check-city
"$folder/check-city" --test "$folder/continuous.fel" "$folder/city-recovery" | tee "$folder/city-recovery.log"
if [[ -n "${FEL_RECOVERY_SAMPLE:-}" ]]; then
    "$folder/check-city" --recover "$FEL_RECOVERY_SAMPLE" "$folder/sample-recovery" | tee "$folder/sample-recovery.log"
fi

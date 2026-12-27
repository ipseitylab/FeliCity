#!/bin/bash
# Regenerate signed, first-party work sites exclusively from source fixtures.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
stage="$(mktemp -d "$PWD/.build/Practice.XXXXXX")"
trap 'rm -rf "$stage"' EXIT
out="Sources/Felicity/Resources/Practice"
samples=(01-Junction 02-Turbine 03-BRT 04-SkyBRT 05-Courts 06-Street 07-Airport 08-Diamond)
FELICITY_SCENE_OUTPUT="$stage" swift test --disable-xctest --jobs 6 --filter PlaytestSceneTests
"$(swift build --show-bin-path)/Felicity" --practice-cards "$stage"
for key in "${samples[@]}"; do
  test -s "$stage/$key.fel" && test -s "$stage/$key.png" || exit 1
done
mkdir -p "$out"
for key in "${samples[@]}"; do
  install -m 644 "$stage/$key.fel" "$stage/$key.png" "$out/"
done
swift test --disable-xctest --jobs 6 --filter bundledCitiesReopenWithRoutesAndReservations

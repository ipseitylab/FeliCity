#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift build --jobs 6 --product Felicity -c release
run="$(swift build -c release --show-bin-path)/Felicity"
out="Sources/Felicity/Resources/Examples"
stage="$(mktemp -d .build/Examples.XXXXXXXX)"
trap 'rm -rf "$stage"' EXIT
# Pass a non-image selector to omit frame captures. All route, movement,
# enrolment, reload and billing checks still run.
for scene in cycle-check campus-check courtyard signal-check hubs port-check aviation-check expressway-check interchange-check fire-check; do
  MTL_DEBUG_LAYER=1 "$run" "--$scene" "$stage" archive-only
done
for sample in Southbank Academy Confluence Signals Courtyard EastShoal Skyport Expressway Interchange Turnout; do
  test -s "$stage/$sample.fel"
done
mkdir -p "$out"
for sample in Southbank Academy Confluence Signals Courtyard EastShoal Skyport Expressway Interchange Turnout; do
  install -m 644 "$stage/$sample.fel" "$out/$sample.fel"
done
# The release driver runs the full Debug and Release suites after assembling
# the bundle. Keep the standalone check, but avoid a Release → Debug →
# Release target switch between two steps of the same app build.
if [[ "${1:-}" != --stage-for-release ]]; then
  swift test --disable-xctest --filter bundledCitiesReopenWithRoutesAndReservations
fi

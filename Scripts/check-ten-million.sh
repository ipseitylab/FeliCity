#!/bin/bash
# An opt-in player-clock run using only generated files in a new folder.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
work=$(mktemp -d "$PWD/.build/ten-million.XXXXXXXX")
echo "Keeping generated cities and logs in $work"
unset FEL_BATCH_CLOCK FEL_RESTART_CHECKPOINT FEL_CAPTURE_HOURS FEL_CACHE_DRILL FEL_VERIFIED_SAMPLE FEL_TEN_MILLION_OUTPUT
export FEL_DESPAWN=0 FEL_LIVE_WIDTH=1440 SWIFT_DETERMINISTIC_HASHING=1
FEL_TEN_MILLION_OUTPUT="$work" swift test -c release --jobs 5 --disable-xctest --no-parallel --filter TenMillionSaveTests
exe="$(swift build -c release --show-bin-path)/Felicity"
test -x "$exe"
test -s "$work/TenMillion.fel"
"$exe" --input-check "$work/TenMillion.fel" | tee "$work/open.log"
FEL_RESTART_CHECKPOINT="$work/TenMillion.fel" "$exe" --endurance 42 1 "$work/Day1.fel" 971 | tee "$work/day1.log"
FEL_VERIFIED_SAMPLE="$work/Day1.fel" swift test -c release --jobs 5 --disable-xctest --no-parallel --filter SaveEvolutionTests | tee "$work/roundtrip.log"
"$exe" --input-check "$work/Day1.fel" | tee "$work/reopen.log"
FEL_CACHE_DRILL=1 FEL_RESTART_CHECKPOINT="$work/Day1.fel" "$exe" --endurance 42 6 "$work/Day7.fel" 971 | tee "$work/day7.log"
Scripts/check-week.sh --audit-only "$work/Day1.fel" "$work/Day7.fel" | tee "$work/audit.log"
# The general endurance gate permits population decline. This fixture
# must stay at or above ten million on every audited hour across both runs.
for stage in day1 day7; do
    awk '/^Hourly audits / { minimum=$6+0 } END { exit !(minimum >= 10000000) }' "$work/$stage.log" || {
        echo "Missing hourly audit or population below ten million in $stage" >&2
        exit 1
    }
done
for mode in rapid compact dense; do
    grep -q "City round trip $mode .* individual records" "$work/roundtrip.log"
done
echo "Ten million residents verified across all 168 hours and three save formats."

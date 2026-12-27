#!/bin/bash
# Northbank ten-million fixture starts at city hour 32. Only write into a
# fresh working directory. Existing baseline saves are copied, never updated.
set -euo pipefail
cd "$(dirname "$0")/.."
unset FEL_BATCH_CLOCK FEL_RESTART_CHECKPOINT FEL_CAPTURE_HOURS FEL_CACHE_DRILL FEL_VERIFIED_SAMPLE FEL_TEN_MILLION_OUTPUT FEL_EMPLOYMENT_DIR FEL_QUEUE_LOG
export FEL_DESPAWN=0 SWIFT_DETERMINISTIC_HASHING=1
tests=(swift test -c release --jobs 5 --disable-xctest --no-parallel)
traffic_status=0
run_branch() {
    local name=$1 days=$2 source=$3 hours=$4 result
    if FEL_RESTART_CHECKPOINT="$source" FEL_CAPTURE_HOURS="$hours" \
        "$exe" --endurance 42 "$days" "$work/$name.fel" 971 2>&1 | tee "$work/$name.log"; then
        return 0
    else
        result=$?
    fi
    # Endurance reports traffic waits only after checking the final save.
    # Keep its failure, but still run and audit the other employment branch.
    if [[ $result == 1 && -s "$work/$name.fel" ]] &&
        grep -q "^Hourly audits $((days*24)) " "$work/$name.log" &&
        grep -Fxq 'at least one 300s wait requires review' "$work/$name.log"; then
        echo "Traffic wait in $name. Continuing the employment comparison." >&2
        traffic_status=1
        return 0
    fi
    return "$result"
}
if [[ "$#" == 2 && "$1" == --audit-only ]]; then
    work="$(cd "$2" && pwd)"
else
    if [[ $# -gt 1 || "${1:-}" == --audit-only ]]; then
        echo "Usage: $0 [original-northbank.fel | --audit-only directory]" >&2
        exit 2
    fi
    mkdir -p .build
    work="$(mktemp -d "$PWD/.build/employment-replay.XXXXXXXX")"
    echo "Keeping generated checkpoints and logs in $work"
    if [[ $# -eq 1 ]]; then
        cp "$1" "$work/start.fel"
        "${tests[@]}" --filter StaffingReviewTests
    else
        FEL_TEN_MILLION_OUTPUT="$work" "${tests[@]}" --filter tenMillionResidentRoundTrip
        mv "$work/TenMillion.fel" "$work/start.fel"
    fi
    exe="$(swift build -c release --show-bin-path)/Felicity"
    run_branch fixed 30 "$work/start.fel" 56,200,224,368,392,416,536,704,728
    run_branch resumed 23 "$work/fixed.h200.fel" 224,368,392,416,536,704,728
fi
# Flows between checkpoints matter even if the last employment count agrees.
python3 - "$work" <<'PY'
import csv
import pathlib
import sys

def rows(stem, offset):
    path = pathlib.Path(sys.argv[1]) / (stem + ".fel.industries.csv")
    result = {}
    with path.open() as stream:
        records = csv.DictReader(stream)
        if not {"day", "use", "workers", "profit", "payroll", "cash"} <= set(records.fieldnames or []):
            sys.exit(f"Missing industry columns in {stem}")
        for row in records:
            day = int(row.pop("day")) + offset
            key = day, row.pop("use")
            if key in result:
                sys.exit(f"Duplicate industry record {key}")
            if None in row or any(value in (None, "") for value in row.values()):
                sys.exit(f"Incomplete industry record {key}")
            result[key] = row
    sectors = {use for _, use in result}
    if len(sectors) != 12 or set(result) != {(d, use) for d in range(offset + 1, 31) for use in sectors}:
        sys.exit(f"Missing or unexpected sector or day in {stem}")
    return result

full = rows("fixed", 0)
resumed = rows("resumed", 7)
for key in sorted({k for k in full if k[0] > 7} | resumed.keys()):
    if full.get(key) != resumed.get(key):
        sys.exit(f"Industry ledger differs on {key}")
print(f"Matched {len(resumed)} daily industry records after day 7")
PY
FEL_EMPLOYMENT_DIR="$work" "${tests[@]}" --filter employmentReplay
if [[ $traffic_status != 0 ]]; then
    echo "Employment replay passed. Endurance still requires traffic review." >&2
    exit "$traffic_status"
fi

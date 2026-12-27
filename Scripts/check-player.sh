#!/bin/bash
# Exercise the real player. Never alter the signed original or player data.
set -euo pipefail
cd "$(dirname "$0")/.."
app="${1:-Build/FeliCity.app}"
mkdir -p .build
work="$(mktemp -d .build/player-check.XXXXXX)"
trap 'rm -rf "$work"' EXIT
python3 Scripts/check-release.py "$app"
"$app/Contents/MacOS/FeliCity" --check-install "${@:2}"
# A valid installation is not evidence of a particular publisher. Check
# against an unrelated team before testing a deliberately damaged copy.
otherTeam="ZZ00ZZ00ZZ"
if scriptsTeam=$(/usr/bin/codesign -dvv "$app" 2>&1 | sed -n 's/^TeamIdentifier=//p') && [[ "$scriptsTeam" == "$otherTeam" ]]; then
  otherTeam="YY00YY00YY"
fi
if Scripts/verify-origin.sh "$otherTeam" "$app" >"$work/origin" 2>&1; then
  echo "App attributed to an unrelated developer team" >&2
  exit 1
fi
grep -Eq 'requirement|satisfy' "$work/origin" || { cat "$work/origin" >&2; exit 1; }
echo "Unrelated release team rejected."
ditto "$app" "$work/FeliCity.app"
copy="$work/FeliCity.app/Contents"
payload="$copy/Resources/Felicity_Felicity.bundle/Contents/Resources/Resources/Convert.py"
if [[ -f "${payload}c" ]]; then payload="${payload}c"; fi
test -f "$payload"
printf '\n# integrity probe\n' >>"$payload"
if codesign --verify --deep --strict "$work/FeliCity.app" >"$work/audit" 2>&1; then
  echo "Damaged copy passed signature verification" >&2
  exit 1
fi
status=0
"$copy/MacOS/FeliCity" --check-install >"$work/check" 2>&1 || status=$?
if [[ "$status" != 78 ]] || ! grep -q 'Invalid player signature' "$work/check"; then
  cat "$work/check" >&2
  echo "Expected a clean integrity failure, got $status" >&2
  exit 1
fi
codesign --verify --deep --strict "$app"
echo "Altered adapter rejected by codesign and the player. Original verified."

#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source Scripts/version.conf
case "${1:-}" in
  --distribution) python3 Scripts/check-signing.py ;;
  ""|--extended|--image-only|--package-only|--source-only) ;;
  *) echo "Unknown packaging mode" >&2; exit 2 ;;
esac
dest="$PWD/Build"
export PYTHONDONTWRITEBYTECODE=1
mkdir -p "$dest" .build
python3 Scripts/check-specs.py

# Diagnostics, captures and long runs are opt-in. Never package their outputs.
if [[ "${1:-}" == --extended ]]; then
  log="$PWD/Reports/Playtest13/Acceptance"
  mkdir -p "$log"
  bash Scripts/rebuild-examples.sh --stage-for-release >"$log/rebuild.log" 2>&1
  bash Scripts/app.sh --qa >"$log/build.log" 2>&1
  mkdir -p Reports/Playtest13/Performance
  executable="$dest/FeliCity-QA.app/Contents/MacOS/FeliCity"
  "$executable" --interface "$dest/MenuPreview" menu >"$log/menu.log" 2>&1
  FEL_ROUTE_VERIFY=1 FEL_ROUTE_STATS=1 "$executable" --district-check 42 1 >Reports/Playtest13/Performance/walk-costs.log 2>&1
  swift test --disable-xctest --no-parallel >"$log/debug-tests.log" 2>&1
  bash Scripts/verify.sh >"$log/testing.log" 2>&1
  MTL_DEBUG_LAYER=1 "$executable" --verify "$log" >"$log/render.log" 2>&1
  MTL_DEBUG_LAYER=1 "$executable" --smoke >"$log/smoke.log" 2>&1
  "$executable" --benchmark "$log" >"$log/gpu.log" 2>&1
  for n in 2 3; do
    "$executable" --benchmark ".build/Playtest13/Render-$n" >"$log/gpu-$n.log" 2>&1
  done
  "$executable" --million-render .build/Playtest13/Million >Reports/Playtest13/Performance/native-million.log 2>&1
  MTL_CAPTURE_ENABLED=1 "$executable" --trace "$log" >"$log/trace.log" 2>&1
  /usr/bin/time -l "$executable" --soak >"$log/soak.log" 2>&1
  python3 Scripts/traffic-regression.py --exe "$executable" --case metro --case northbank >"$log/traffic-matrix.log" 2>&1
  bash Scripts/playtest.sh "$executable" >"$log/scenes.log" 2>&1
  mkdir -p Reports/Playtest13/Fleet
  MTL_DEBUG_LAYER=1 "$executable" --fleet-run Reports/Playtest13/Fleet >Reports/Playtest13/Fleet/render.log 2>&1
  for blocks in 13 42; do
    "$executable" --cad-bench "$blocks"
  done >"$PWD/Reports/Playtest13/Performance/cad.log" 2>&1
  FEL_LIVE_WIDTH=3840 "$executable" --live .build/Playtest13/Long 42 125 >Reports/Playtest13/Performance/live-hour.log 2>&1
  bash Scripts/check-week.sh "$executable"
  python3 Scripts/traffic-regression.py --exe "$executable" --jobs 4 \
    --case regional --case westport-1193 --case northbank-971 --case westport-971 \
    --case regional-1193 --case regional-971 --case northbank-1193 --case northbank-432 \
    --case metro-432 >"$log/traffic-seeds.log" 2>&1
  replays=()
  files=()
  for name in Metro Northbank Metro-432 Regional Regional971 Regional1193 Westport971 Westport1193 Northbank-432 Northbank971 Northbank1193; do
    replays+=(--replay "$log/$name.fel")
    files+=("$log/$name.fel")
  done
  python3 Scripts/traffic-regression.py --exe "$executable" --jobs 3 "${replays[@]}" >"$log/traffic-replays.log" 2>&1
  bash Scripts/check-week.sh --audit-only "${files[@]}" >"$log/traffic-accounts.log" 2>&1
fi

if [[ "${1:-}" != --source-only ]]; then
  python3 Scripts/assets.py
  if [[ "${1:-}" != --package-only && "${1:-}" != --image-only ]]; then
    if [[ "${1:-}" != --extended ]]; then
      swift test -c release --disable-xctest --no-parallel --jobs 5
    fi
    if [[ "${1:-}" == --distribution ]]; then
      bash Scripts/app.sh --distribution
    else
      bash Scripts/app.sh --binary-only
    fi
  fi
  bash Scripts/check-player.sh "$dest/FeliCity.app"
  python3 Scripts/homepage.py
  if [[ "${1:-}" == --distribution ]]; then
    bash Scripts/player-image.sh --distribution
  else
    bash Scripts/player-image.sh
  fi
  exit 0
fi

# The optional source archive stays separate from the player and homepage.
(cd "$dest/Public-$version" && shasum -a 256 -c SHA256SUMS.txt)
work="$(mktemp -d "$PWD/.build/release.XXXXXX")"
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/source/Felicity"
for f in README.md LICENSE Package.swift .gitignore Art Fixtures Shaders Docs Tests Scripts Sources; do
  ditto "$f" "$work/source/Felicity/$f"
done
(cd "$work/source/Felicity" && python3 Scripts/check-specs.py)
(cd "$work/source" && /usr/bin/zip -q -r "$work/source.zip" Felicity -x '*/.DS_Store' '*.blend1' '__MACOSX/*' '*/__pycache__/*')
python3 - "$work/source.zip" <<'PY'
import sys, zipfile
from pathlib import Path
with zipfile.ZipFile(sys.argv[1]) as archive:
    names=archive.namelist()
    samples={x for x in names if x.endswith('.fel')}
    expected={'Felicity/Sources/Felicity/Resources/Examples/'+x+'.fel' for x in ['Southbank','Academy','Confluence','Signals','Courtyard','EastShoal','Skyport','Expressway','Interchange','Turnout']}
    expected.update('Felicity/Sources/Felicity/Resources/Practice/'+x+'.fel' for x in
                    ['01-Junction','02-Turbine','03-BRT','04-SkyBRT','05-Courts','06-Street','07-Airport','08-Diamond'])
    assert samples==expected, samples
    assert not any(x.endswith(('.dmg','.metallib','.air','.fel.previous')) or '/.build/' in x or '.app/' in x for x in names)
    roots=['README.md','LICENSE','Package.swift','.gitignore','Art','Fixtures','Shaders','Docs','Tests','Scripts','Sources']
    verified=0
    for name in roots:
        root=Path(name)
        for f in ([root] if root.is_file() else root.rglob('*')):
            if not f.is_file() or f.name=='.DS_Store' or f.suffix=='.blend1' or '__pycache__' in f.parts:
                continue
            entry=archive.getinfo('Felicity/'+f.as_posix())
            if archive.read(entry)!=f.read_bytes():
                raise SystemExit(f'Content changed in source archive: {f}')
            if (entry.external_attr>>16)&0o111 != f.stat().st_mode&0o111:
                raise SystemExit(f'Executable mode changed in source archive: {f}')
            verified+=1
    print(f'Source archive checked • {verified} source and asset files matched • 10 cities and 8 workshops • no user saves or compiled products')
PY
mv -f "$work/source.zip" "$dest/FeliCity-$version-source.zip"
/usr/bin/unzip -tq "$dest/FeliCity-$version-source.zip"
(cd "$dest" && shasum -a 256 "FeliCity-$version-source.zip" >"FeliCity-$version-source.sha256" && shasum -a 256 -c "FeliCity-$version-source.sha256")

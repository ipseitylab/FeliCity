#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
exe="${1:-Build/FeliCity-QA.app/Contents/MacOS/FeliCity}"
base=Reports/Playtest13
mkdir -p "$base/Acceptance" "$base/Performance" .build/Playtest13
test -x "$exe"
part="${2:-all}"
case "$part" in
  all|performance|month|scenes) ;;
  *) printf 'Use all, performance, month or scenes.\n' >&2; exit 64 ;;
esac
if [[ "$part" = all || "$part" = performance ]]; then
  # Keep keyboard timing and the real-time run independent of captures and
  # the headless simulation. Only generated worlds are used by this script.
  for item in academy million; do
    if [[ "$item" = academy ]]; then place=Sources/Felicity/Resources/Examples/Academy.fel; else place=42; fi
    FEL_LIVE_WIDTH=1920 MTL_DEBUG_LAYER=1 "$exe" --input-check "$place" > "$base/Performance/motion-final-$item.log" 2>&1
  done
  # Replay the keys on the actual opening city and Northbank without API
  # validation. Keep the instrumented runs above for correctness checks.
  FEL_LIVE_WIDTH=1920 "$exe" --input-check Sources/Felicity/Resources/Examples/Southbank.fel > "$base/Performance/input-southbank.log" 2>&1
  FEL_LIVE_WIDTH=1920 "$exe" --input-check Sources/Felicity/Resources/Examples/Skyport.fel > "$base/Performance/input-skyport.log" 2>&1
  FEL_LIVE_WIDTH=1920 "$exe" --input-check 42 > "$base/Performance/input-million.log" 2>&1
  "$exe" --live .build/Playtest13/Live 42 10 > "$base/Performance/live-million.log" 2>&1
fi
export MTL_DEBUG_LAYER=1
if [[ "$part" = all || "$part" = month ]]; then
  FEL_BATCH_CLOCK=1 "$exe" --fleet-days .build/Playtest13/Month 720 Sources/Felicity/Resources/Examples/Academy.fel > "$base/Acceptance/campus-720.log" 2>&1
fi
if [[ "$part" != all && "$part" != scenes ]]; then exit 0; fi
checkFrame(){
 local folder="$1" flag="$2"; shift 2
 mkdir -p "$base/$folder"
 nice -n 8 "$exe" "--$flag" "$base/$folder" "$@" > "$base/$folder/render.log" 2>&1 || { tail -12 "$base/$folder/render.log" |cut -c1-230;exit 1; }
 echo "$folder";tail -3 "$base/$folder/render.log" |cut -c1-210
}
checkFrame Scenes/Campuses campus-check
checkFrame Scenes/Rail hubs
checkFrame Scenes/Traffic signal-check
checkFrame Scenes/Access courtyard
checkFrame Scenes/Walk street-life
checkFrame Scenes/Southbank cycle-check
checkFrame Interface/Street interface clock street-tray cycle-tool cycle-hover cycle-placed cycle-map cycle-law motor-law patrol patrol-ward care-finance care-local care-override resident-summary business business-talent business-burden business-ward city-finance city-court city-justice city-offices school-shelf school-single
checkFrame Interface/StreetSmall interface small cycle-tool cycle-hover cycle-law motor-law patrol care-finance care-override resident-summary business city-finance school-shelf
checkFrame Interface/StreetEnglish interface small en street-tray cycle-tool cycle-law patrol care-finance care-override business business-burden business-talent city-finance city-justice
checkFrame Interface/Campuses interface lab=Sources/Felicity/Resources/Examples/Academy.fel ground units clinic-plan clinic-unit care faculty paving airline insurance
checkFrame Interface/Traffic interface lane-kit tidal turn-stage phase-heads
checkFrame Interface/Rail interface interchange build-hsr switch-hsr build-pair
checkFrame Interface/English interface en small lab=Sources/Felicity/Resources/Examples/Academy.fel units care airline
checkFrame Interface/Small interface small lane-kit tidal turn-stage phase-heads
checkFrame Interface/Civil interface span bore river-a river-b
checkFrame Interface/Hydrology interface inlet effluent river-control region-open
checkFrame Interface/Atlas interface region-fine region-patch region-world
checkFrame Interface/Community interface city-pulse job-market private-fleet local-survey gallery
checkFrame Interface/Signals interface demand-preview signal-timing progression queue-board
checkFrame Interface/CommunitySmall interface en small private-fleet city-pulse gallery
checkFrame Scenes/Expressway expressway-check
checkFrame Scenes/Transfer interchange-check
checkFrame Scenes/Automatic auto-lights
checkFrame Interface/Interchange interface cross-kit cross-preview cross-edit cross-anchors cross-remove
checkFrame Scenes/Bridges bridge-check
checkFrame Scenes/Aviation aviation-check
checkFrame Scenes/Fire fire-check
checkFrame Scenes/Climate climate-check
checkFrame Scenes/Harbor port-check
checkFrame Scenes/Bus stop-check
checkFrame Interface/Examples interface play-Southbank play-Academy play-Confluence play-Signals play-Courtyard play-EastShoal play-Skyport play-Expressway play-Interchange play-Turnout
checkFrame Interface/Expressway interface deck-kit deck-preview deck-connections deck-anchor divider
checkFrame Interface/Fire interface fire-disaster fire-incident fire-units
checkFrame Interface/Harbor interface harbor yard routes manifest span port-ghost
checkFrame Interface/Aviation interface airport-service airport-airframes airport-freight airport-flows
checkFrame Interface/Transit interface rail-metro rail-120 rail-350 rail-services
checkFrame Interface/Information interface lens-attainment lens-nursery lens-primary lens-junior lens-senior lens-police lens-fire lens-internet lens-calls lens-traffic lens-closed radio-tray radio-site
checkFrame Interface/InfoSmall interface en small lens-internet radio-tray radio-site
checkFrame Interface/AirSmall interface en small airport-service airport-airframes airport-freight airport-flows

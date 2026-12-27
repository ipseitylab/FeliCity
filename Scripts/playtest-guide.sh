#!/bin/bash
# Capture an offline companion to the eight playable work sites using only
# off-screen AppKit views and the game's own Metal render target.
set -euo pipefail
cd "$(dirname "$0")/.."
source Scripts/version.conf
mkdir -p .build Build
run="${1:-.build/release/Felicity}"
if [[ $# == 0 ]]; then swift build -c release --jobs 6 --product Felicity; fi
if [[ ! -x "$run" ]]; then echo "Missing tool build: $run" >&2; exit 1; fi
capture="$(mktemp -d "$PWD/.build/PlayGuide.XXXXXX")"
trap 'rm -rf "$capture"' EXIT
hud(){ "$run" --interface "$capture" "$@"; }
scene(){ "$run" "--$1" "$capture" "${@:2}"; }
hud hub-preview hub-built hub-profile hub-diamond hub-diamond-foot hub-diamond-section
hud profile-edit profile-bank range-preview
hud access-brt access-section access-builder
hud rail-350 rail-services
hud works-retrofit works-ledger
hud policy-hail policy-screen lens-price lens-geology lens-supply
hud court-zone court-built court-gate
hud field-offer field-flow field-runways field-terminal
hud kit-proposal kit-building
hud menu-inline
scene signal-check pocket guide reversed
scene materials-check street arcade night
scene stop-check brt-surface brt-deck brt-platform stop-shelter
xcrun swift Scripts/guide.swift "$capture" "$capture/Playtest15.html" --playtest
mv "$capture/Playtest15.html" "Build/FeliCity-$version-Playtest.html"

#!/bin/bash
# Build a local playtest disk without touching the app in Build/ or player saves.
set -euo pipefail
cd "$(dirname "$0")/.."
source Scripts/version.conf
dest="$PWD/Build"
case "${1:-}" in
  "") bash Scripts/app.sh --playtest ;;
  --use-built) ;;
  *) echo "Usage: Scripts/pack-playtest.sh [--use-built]" >&2; exit 2 ;;
esac
app="$dest/Release-$version/FeliCity.app"
FELICITY_EXPECT_CHANNEL=local python3 Scripts/check-release.py "$app"
test "$version" = "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")"
title="FeliCity-$version-Playtest-arm64"
examples="Playtest-$version"
city="Chengwan-$version"
work="$(mktemp -d "$PWD/.build/Playtest.XXXXXX")"
stage="$work/Install"
mount="$work/Volume"
mounted=0
eject(){
  if [[ "$mounted" = 1 ]]; then
    for i in 1 2 3 4 5; do
      if /usr/sbin/diskutil eject "$mount"; then mounted=0; return 0; fi
      sleep "$i"
    done
    return 1
  fi
}
cleanup(){
  eject || return 1
  if ! /sbin/mount | grep -F " on $mount " >/dev/null; then rm -rf "$work"; fi
}
trap cleanup EXIT
mkdir -p "$stage/$examples" "$mount"
ditto "$app" "$stage/FeliCity.app"
ln -s /Applications "$stage/Applications"
guide="FeliCity-$version-Playtest.html"
if [[ -f "$dest/$guide" ]]; then cp "$dest/$guide" "$stage/$guide"; fi
cp Docs/{Scenarios,Chengwan,PlayerGuide,AssetPacks}.md "$stage/"
# The standalone guide sits outside the repository tree.
sed "s|(\.\./LICENSE)|(https://github.com/ipseitylab/FeliCity/blob/v$version/LICENSE)|g" Docs/BuildOrigin.md > "$stage/BuildOrigin.md"
kit="$stage/$examples/CreatorKit"
mkdir -p "$kit"
cp -R Fixtures/CityKit Fixtures/CityKit-Catalog.json Sources/FelicityContracts/EditorPreset.swift "$kit/"
sed -e "s|\.\./Fixtures/|$examples/CreatorKit/|g" \
    -e "s|\.\./Sources/FelicityContracts/|$examples/CreatorKit/|g" \
    -e "s|\.\./Sources/Felicity/Resources/|$examples/|g" \
    Docs/CommunityKit.md > "$stage/CommunityKit.md"
cp Sources/Felicity/Resources/{CityKit,Waterfront}.felpack "$stage/$examples/"
sample=(01-Junction 02-Turbine 03-BRT 04-SkyBRT 05-Courts 06-Street 07-Airport 08-Diamond)
# Read the signed bundle, never a player's editable copies. The generated
# examples and the bundled snapshots have separate regression tests.
practice="$app/Contents/Resources/Felicity_Felicity.bundle/Contents/Resources/Resources/Practice"
swift test --jobs 6 --disable-xctest --filter 'PlaytestSceneTests|bundledCitiesReopenWithRoutesAndReservations'
runner="$(swift build --show-bin-path)/Felicity"
test -x "$runner"
mkdir -p "$work/Checks"
for key in "${sample[@]}"; do
  install -m 644 "$practice/$key.fel" "$stage/$examples/$key.fel"
  # A save can render and clear its test traffic even if its pedestrian
  # graph is invalid for the next hourly settlement. Run the exact staged
  # files for a player day, and keep all checkpoints outside the volume.
  log="$work/Checks/$key.log"
  if ! FEL_RESTART_CHECKPOINT="$stage/$examples/$key.fel" FEL_BATCH_CLOCK=0 FEL_DESPAWN=0 \
       FEL_CAPTURE_HOURS="" FEL_QUEUE_LOG="" FEL_CACHE_DRILL=0 \
       "$runner" --endurance 13 1 "$work/Checks/$key.fel" >"$log" 2>&1 ||
     ! grep -q '^Calendar .* • player$' "$log" ||
     ! grep -q '^Hourly audits 24 ' "$log" ||
     ! grep -q '^Restart checkpoint ' "$log" ||
     ! grep -q '^Requests .*removals 0\.$' "$log"; then
    echo "Playtest day failed for $key" >&2
    tail -30 "$log" >&2
    exit 1
  fi
  printf '%s • ' "$key"
  grep '^Hourly audits ' "$log"
done
# Generate fresh playable bonus saves independently of anything the player
# may have opened in Build/. Include the matching measured policy outcomes.
bash Scripts/commute-playtest.sh "$stage/$city"
hdiutil create -quiet -volname "FeliCity $version" -srcfolder "$stage" -format UDZO -fs HFS+ -imagekey zlib-level=8 "$work/$title.dmg"
hdiutil verify "$work/$title.dmg"
/usr/sbin/diskutil image attach --nobrowse --readOnly --mountPoint "$mount" "$work/$title.dmg"
mounted=1
cmp "$app/Contents/MacOS/FeliCity" "$mount/FeliCity.app/Contents/MacOS/FeliCity"
test "$(readlink "$mount/Applications")" = /Applications
for key in "${sample[@]}"; do
  cmp "$mount/$examples/$key.fel" "$practice/$key.fel"
done
diff -qr "$kit" "$mount/$examples/CreatorKit"
diff -qr "$stage/$city" "$mount/$city"
(cd "$mount/$city" && shasum -a 256 -c Checksum.sha256)
if [[ -f "$stage/$guide" ]]; then cmp "$stage/$guide" "$mount/$guide"; fi
for f in "$stage"/*.md "$stage/$examples"/*.felpack; do cmp "$f" "$mount/${f#"$stage/"}"; done
FELICITY_EXPECT_CHANNEL=local FELICITY_EXPECT_BUILD="$(plutil -extract CFBundleVersion raw "$app/Contents/Info.plist")" \
  python3 Scripts/check-release.py "$mount/FeliCity.app"
"$mount/FeliCity.app/Contents/MacOS/FeliCity" --check-install
eject
mv "$work/$title.dmg" "$dest/"
mkdir -p "$dest/$examples"
for f in "$stage/$examples"/*.fel "$stage/$examples"/*.felpack; do
  if [[ ! -e "$dest/$examples/$(basename "$f")" ]]; then cp "$f" "$dest/$examples/"; fi
done
for f in "$stage"/*.md; do
  name="$(basename "$f")"
  sed "s|($examples/|(|g" "$f" > "$dest/$examples/$name"
done
if [[ ! -e "$dest/$examples/CreatorKit" ]]; then cp -R "$kit" "$dest/$examples/"; fi
if [[ ! -e "$dest/$city" ]]; then cp -R "$stage/$city" "$dest/$city"; fi
(cd "$dest" && shasum -a 256 "$title.dmg" > "$title.sha256" && shasum -a 256 -c "$title.sha256")
ls -lh "$dest/$title.dmg"

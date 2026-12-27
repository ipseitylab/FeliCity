#!/bin/bash
# Package a checked, binary-only player. Never stage the checkout or development exports.
set -euo pipefail
cd "$(dirname "$0")/.."
source Scripts/version.conf
export PYTHONDONTWRITEBYTECODE=1
case "${1:-}" in
  "") export FELICITY_EXPECT_CHANNEL=local ;;
  --distribution)
    python3 Scripts/check-signing.py
    export FELICITY_EXPECT_CHANNEL=developerID
    ;;
  *) echo "Usage: Scripts/player-image.sh [--distribution]" >&2; exit 2 ;;
esac
app="$PWD/Build/FeliCity.app"
out="$PWD/Build/Public-$version"
name="FeliCity-$version-arm64.dmg"
mkdir -p .build
python3 - "$out" "$name" <<'PY'
from pathlib import Path
import sys
out = Path(sys.argv[1])
if out.is_symlink() or (out.exists() and any(
    p.name not in {sys.argv[2], "SHA256SUMS.txt", ".DS_Store"} or p.is_symlink() or not p.is_file()
    for p in out.iterdir()
)):
    raise SystemExit(f"Unexpected files or links in release directory: {out}")
PY
work="$(mktemp -d "$PWD/.build/player-media.XXXXXXXX")"
mount="$work/volume"
detach() {
  for delay in 1 2 3 4 5; do
    if ! /sbin/mount | grep -F " on $mount " >/dev/null; then return 0; fi
    if /usr/sbin/diskutil eject "$mount"; then return 0; fi
    sleep "$delay"
  done
  return 1
}
cleanup() {
  detach || return
  rm -rf "$work"
}
trap cleanup EXIT
test -f "$app/Contents/Resources/Felicity_Felicity.bundle/Contents/Resources/Resources/Convert.pyc"
python3 Scripts/check-release.py "$app"
mkdir "$work/stage" "$mount"
ditto --norsrc --noextattr --noacl "$app" "$work/stage/FeliCity.app"
ln -s /Applications "$work/stage/Applications"
codesign --verify --deep --strict "$work/stage/FeliCity.app"
hdiutil create -quiet -volname "FeliCity $version" -srcfolder "$work/stage" -format UDZO -fs HFS+ -imagekey zlib-level=8 "$work/$name"
if [[ "$FELICITY_EXPECT_CHANNEL" == developerID ]]; then
  codesign --sign "$FELICITY_SIGN_IDENTITY" --timestamp "$work/$name"
  codesign --verify --strict "$work/$name"
fi
hdiutil verify "$work/$name"
/usr/sbin/diskutil image attach --nobrowse --readOnly --mountPoint "$mount" "$work/$name"
python3 Scripts/check-release.py "$mount/FeliCity.app" "$mount"
if [[ "$FELICITY_EXPECT_CHANNEL" == developerID ]]; then
  Scripts/verify-origin.sh "$FELICITY_TEAM_ID" "$mount/FeliCity.app"
fi
cmp "$mount/FeliCity.app/Contents/MacOS/FeliCity" "$app/Contents/MacOS/FeliCity"
cmp "$mount/FeliCity.app/Contents/Resources/World41.metallib" "$app/Contents/Resources/World41.metallib"
MTL_DEBUG_LAYER=1 xcrun swift Scripts/check-depth.swift "$mount/FeliCity.app/Contents/Resources/World41.metallib"
"$mount/FeliCity.app/Contents/MacOS/FeliCity" --check-install
detach
(cd "$work"; shasum -a 256 "$name" >SHA256SUMS.txt)
mkdir -p "$out"
mv "$work/$name" "$work/SHA256SUMS.txt" "$out/"
(cd "$out"; shasum -a 256 -c SHA256SUMS.txt)

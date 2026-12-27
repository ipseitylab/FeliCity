#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source Scripts/version.conf
export PYTHONDONTWRITEBYTECODE=1
mkdir -p .build/app Build
work="$(mktemp -d .build/app/build.XXXXXX)"
trap 'rm -rf "$work"' EXIT
name=FeliCity
output=Build
channel=local
scratch=.build/player
identity=-
sign=(--options runtime --timestamp=none)
flags=(-c release)
case "${1:-}" in
  --qa)
    name=FeliCity-QA
    channel=qa
    sign=(--timestamp=none)
    ;;
  ""|--distribution|--community|--playtest|--binary-only)
    if [[ "${1:-}" == --playtest ]]; then output="Build/Release-$version"; fi
    # Keep the QA compiler cache and its debugging symbols separate.
    export FELICITY_PLAYER_BUILD=1
    if [[ "${1:-}" == --community ]]; then
      name="Community City"
      scratch=.build/community
      channel=community
      flags+=(-Xswiftc -DFELICITY_COMMUNITY)
    fi
    flags+=(--scratch-path "$scratch" -Xswiftc -DFELICITY_PLAYER
      -Xswiftc -Xfrontend -Xswiftc -disable-reflection-names
      -Xcc "-fmacro-prefix-map=$PWD=.")
    if [[ "${1:-}" == --distribution ]]; then
      python3 Scripts/check-signing.py
      identity="$FELICITY_SIGN_IDENTITY"
      team="$FELICITY_TEAM_ID"
      channel=developerID
      flags+=(-Xswiftc -DFELICITY_DISTRIBUTION -Xcc "-DFELICITY_TEAM=$team")
      sign=(--options runtime --timestamp)
    fi
    ;;
  *) echo "Usage: Scripts/app.sh [--qa | --community | --playtest | --distribution | --binary-only]" >&2; exit 2 ;;
esac
# Bind the local player to the exact repository URL used by codesign.
# The bundle identifier and the other signing channels are independent.
if [[ "$channel" == local ]]; then
  digest="$(printf %s "$adhoc_id" | shasum -a 256 | awk '{print $1}')"
  sign+=(--identifier "$adhoc_id")
  flags+=(-Xswiftc -DFELICITY_LOCAL_SITE -Xcc "-DFELICITY_LOCAL_ID_DIGEST=$digest")
fi
app="$work/$name.app"
contents="$app/Contents"
mkdir -p "$contents/MacOS" "$contents/Resources"
xcrun swift Scripts/icon.swift "$work/Felicity.iconset" "$channel"
iconutil -c icns "$work/Felicity.iconset" -o "$contents/Resources/Felicity.icns"
swift build --jobs 6 --product Felicity "${flags[@]}"
bin="$(swift build "${flags[@]}" --show-bin-path)"
cp "$bin/Felicity" "$contents/MacOS/FeliCity"
for target in Felicity FelicityContracts; do
  ditto "$bin/Felicity_$target.bundle" "$contents/Resources/Felicity_$target.bundle"
done
Scripts/metal.sh Sources/Felicity/Resources/World.metal "$contents/Resources/World41.metallib"
# The app loads the single offline library. SwiftPM development builds retain
# the matching source and use the same language guard with MTL4Compiler.
rm -f "$contents/Resources/Felicity_Felicity.bundle/Contents/Resources/Resources/World.metal"
find "$contents/Resources" -type f -name '.DS_Store' -delete
if [[ "${1:-}" == --binary-only || "$channel" == developerID ]]; then
  python3 Scripts/compiled_adapter.py "$contents/Resources/Felicity_Felicity.bundle/Contents/Resources/Resources"
fi
test -s "$contents/Resources/World41.metallib"
test "$(find "$contents" -type f -name '*.metallib' | wc -l | tr -d ' ')" = 1
test "$(lipo -archs "$contents/MacOS/FeliCity")" = arm64

# Serialize numbering through installation. Keep a separate last successful
# build per output so that QA and playtest builds never invalidate the player.
mkdir -p "$output"
record="$output/.$name.build"
exec 9>>.build/app/install.lock
build="$(python3 - "$build" "$record" "$output/$name.app" <<'PY'
import fcntl
import plistlib
import sys
from pathlib import Path

fcntl.flock(9, fcntl.LOCK_EX)  # fd 9 stays open in the parent shell
record = Path(sys.argv[2])
plist = Path(sys.argv[3]) / "Contents/Info.plist"
last = int(record.read_text()) if record.exists() else 0
if plist.is_file():
    last = max(last, int(plistlib.loads(plist.read_bytes())["CFBundleVersion"]))
print(max(int(sys.argv[1]), last + 1))
PY
)"
printf '%s\n' "$build" > "$work/build-number"
cat > "$contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>FeliCity</string>
<key>CFBundleDisplayName</key><string>FeliCity</string>
<key>CFBundleIdentifier</key><string>city.felicity.mac</string>
<key>CFBundleExecutable</key><string>FeliCity</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleIconFile</key><string>Felicity.icns</string>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>CFBundleLocalizations</key><array><string>en</string><string>zh-Hans</string></array>
<key>LSMinimumSystemVersion</key><string>27.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSPrincipalClass</key><string>NSApplication</string>
</dict></plist>
PLIST
/usr/libexec/PlistBuddy -c "Add :CFBundleVersion string $build" "$contents/Info.plist"
/usr/libexec/PlistBuddy -c "Add :CFBundleShortVersionString string $version" "$contents/Info.plist"
/usr/libexec/PlistBuddy -c "Add :FelicityChannel string $channel" "$contents/Info.plist"
if [[ "$channel" == community ]]; then
  /usr/libexec/PlistBuddy -c 'Set :CFBundleIdentifier city.felicity.mac.community' "$contents/Info.plist"
  /usr/libexec/PlistBuddy -c 'Set :CFBundleName Community City' "$contents/Info.plist"
  /usr/libexec/PlistBuddy -c 'Set :CFBundleDisplayName Community City' "$contents/Info.plist"
fi
if [[ "$channel" != qa ]]; then
  # Register saved cities only in the player, so a side-by-side QA build
  # never takes over documents opened in Finder.
  python3 - "$contents" "$channel" <<'PY'
import plistlib
import sys
from pathlib import Path

contents = Path(sys.argv[1])
community = sys.argv[2] == "community"
path = contents / "Info.plist"
info = plistlib.loads(path.read_bytes())
kind = "city.felicity.save"
title = "Saved City"
info["CFBundleDocumentTypes"] = [{
    "CFBundleTypeName": title,
    "CFBundleTypeRole": "Editor",
    "LSHandlerRank": "Alternate" if community else "Default",
    "LSItemContentTypes": [kind],
}]
info["UTImportedTypeDeclarations" if community else "UTExportedTypeDeclarations"] = [{
    "UTTypeIdentifier": kind,
    "UTTypeDescription": title,
    "UTTypeConformsTo": ["public.data"],
    "UTTypeTagSpecification": {"public.filename-extension": ["fel"]},
}]
path.write_bytes(plistlib.dumps(info, sort_keys=False))
for locale, label in [("en", "Saved City"), ("zh-Hans", "城市存档")]:
    folder = contents / "Resources" / (locale + ".lproj")
    folder.mkdir(exist_ok=True)
    (folder / "InfoPlist.strings").write_bytes(plistlib.dumps({title: label, kind: label}, fmt=plistlib.FMT_BINARY))
PY
  xcrun strip -S -x "$contents/MacOS/FeliCity"
else
  /usr/libexec/PlistBuddy -c 'Set :CFBundleIdentifier city.felicity.mac.qa' "$contents/Info.plist"
fi
codesign --force --sign "$identity" "${sign[@]}" "$app"
codesign --verify --deep --strict "$app"
if [[ "$channel" == developerID ]]; then
  Scripts/verify-origin.sh "$FELICITY_TEAM_ID" "$app"
fi
if [[ "$channel" != qa ]]; then
  FELICITY_EXPECT_CHANNEL="$channel" FELICITY_EXPECT_BUILD="$build" python3 Scripts/check-release.py "$app"
  "$contents/MacOS/FeliCity" --check-install
fi
if [[ -d "$output/$name.app" ]]; then mv "$output/$name.app" "$work/previous.app"; fi
mv "$app" "$output/"
mv "$work/build-number" "$record"
printf '%s\n' "$PWD/$output/$name.app"

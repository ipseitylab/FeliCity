#!/bin/bash
# Check a signed macOS app from a trusted copy of this script, without
# launching the program. Obtain the expected Team ID independently.
set -euo pipefail
export LC_ALL=C
if [[ $# != 2 || ! "$1" =~ ^[A-Z0-9]{10}$ || ! -d "$2" || "$2" != *.app ]]; then
  echo "Usage: Scripts/verify-origin.sh EXPECTED_TEAM_ID /path/to/FeliCity.app" >&2
  exit 64
fi
team="$1"
app="$(cd -- "$2" && pwd -P)"
rule='identifier "city.felicity.mac" and anchor apple generic'
rule+=' and certificate 1[field.1.2.840.113635.100.6.2.6] exists'
rule+=' and certificate leaf[field.1.2.840.113635.100.6.1.13] exists'
rule+=" and certificate leaf[subject.OU] = \"$team\""
/usr/bin/codesign --verify --strict --deep --all-architectures -R "=$rule" "$app"
plist="$app/Contents/Info.plist"
[[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$plist")" == city.felicity.mac ]]
[[ "$(/usr/libexec/PlistBuddy -c 'Print :FelicityChannel' "$plist")" == developerID ]]
version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$plist")"
printf 'FeliCity %s · Developer ID team %s · signature and packaged resources verified\n' "$version" "$team"


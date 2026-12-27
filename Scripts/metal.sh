#!/bin/bash
set -euo pipefail
input="$1"
library="$2"
mkdir -p "$(dirname "$library")"
work="$(mktemp -d "$(dirname "$library")/msl.XXXXXX")"
trap 'rm -rf "$work"' EXIT
xcrun --sdk macosx metal -std=metal4.1 -mmacosx-version-min=27.0 \
  -fmetal-math-mode=safe -Wall -Werror -c "$input" -o "$work/program.air"
xcrun --sdk macosx metallib "$work/program.air" -o "$work/program.metallib"
mv -f "$work/program.metallib" "$library"
printf 'MSL 4.1 (C++17) / %s\n' "$library"

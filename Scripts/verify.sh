#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export LC_ALL=en_US.UTF-8
out=".build/phase0"
mkdir -p "$out"
printf 'Felicity / Phase 0 / '
date -u '+%Y-%m-%dT%H:%M:%SZ'
xcrun python3 Scripts/check-specs.py
xcodebuild -version
xcrun swift --version
xcrun --sdk macosx metal --version | head -n 2
Scripts/metal.sh Shaders/Contract.metal "$out/Contract41.metallib"
Scripts/metal.sh Sources/Felicity/Resources/World.metal "$out/World41.metallib"
MTL_DEBUG_LAYER=1 xcrun swift Scripts/check-depth.swift "$out/World41.metallib"
xcrun clang++ -std=c++20 -mmacosx-version-min=27.0 -Wall -Wextra -Werror -O3 \
  -ISources/CivicCore Scripts/check-storage.cpp -o "$out/check-storage"
"$out/check-storage"
xcrun clang++ -std=c++20 -mmacosx-version-min=27.0 -Wall -Wextra -Werror -O3 \
  -ISources/CivicCore -ISources/CivicCore/include Sources/CivicCore/Residents.cpp Scripts/check-accounts.cpp -o "$out/check-accounts"
"$out/check-accounts"
xcrun clang++ -std=c++20 -mmacosx-version-min=27.0 -Wall -Wextra -Werror -O3 \
  -ISources/CivicCore -ISources/CivicCore/include Sources/CivicCore/{Residents,Distribution,Geography}.cpp \
  Scripts/check-allocation.cpp -o "$out/check-allocation"
"$out/check-allocation"
swift build --jobs 6 -c release
swift test -c release --disable-xctest
binary="$(swift build -c release --show-bin-path)/felicity-check"
MTL_DEBUG_LAYER=1 "$binary" "$out/Contract41.metallib"

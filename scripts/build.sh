#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

# Release packaging requests a fresh universal bundle and supplies its own signature.
build=(-c release)
if [[ $# == 0 ]]; then
  mkdir -p .build
  stage=$(mktemp -d .build/local.XXXXXXXX)
elif [[ $# == 2 && $1 == --universal ]]; then
  stage=$2
  build+=(--arch arm64 --arch x86_64)
else
  echo "Usage: bash scripts/build.sh [--universal staging-directory]" >&2
  exit 2
fi

swift build "${build[@]}"
bin=$(swift build "${build[@]}" --show-bin-path)
app="$stage/Memento.app"
mkdir "$app"
mkdir -p "$app/Contents/"{MacOS,Resources}
cp Resources/Info.plist "$app/Contents/"
cp Resources/Memento.icns "$app/Contents/Resources/"
cp Sources/Memento/Vendor/* "$app/Contents/Resources/"
exe="$app/Contents/MacOS/Memento"
cp "$bin/Memento" "$exe"

if [[ $# == 2 ]]; then
  lipo "$exe" -verify_arch arm64
  lipo "$exe" -verify_arch x86_64
  exit 0
fi

# Replace only the linker signature in the fresh staging bundle.
codesign -f --sign - "$app"
codesign --verify --strict "$app"
if [[ -e .build/Memento.app ]]; then
  mv .build/Memento.app "$stage/previous.app"
fi
mv "$app" .build/Memento.app
echo "Built .build/Memento.app"

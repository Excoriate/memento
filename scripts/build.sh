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

swift build --disable-automatic-resolution "${build[@]}"
bin=$(swift build "${build[@]}" --show-bin-path)
app="$stage/Memento.app"
mkdir "$app"
mkdir -p "$app/Contents/"{MacOS,Resources,Frameworks}
cp Resources/Info.plist "$app/Contents/"
cp Resources/Memento.icns "$app/Contents/Resources/"
cp Sources/Memento/Vendor/* "$app/Contents/Resources/"
exe="$app/Contents/MacOS/Memento"
cp "$bin/Memento" "$exe"

cli="$app/Contents/Helpers/memento"
mkdir -p "$app/Contents/Helpers" "$app/Contents/Resources/skills/memento"
cp "$bin/memento-cli" "$cli"
cp skills/memento/SKILL.md "$app/Contents/Resources/skills/memento/"
xcrun strip -S "$cli"
codesign -f --sign - --timestamp=none "$cli"
python3 scripts/test_cli.py "$app"


sparkle=.build/artifacts/sparkle/Sparkle
framework="$app/Contents/Frameworks/Sparkle.framework"
ditto "$sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework" "$framework"
cp "$sparkle/LICENSE" "$app/Contents/Resources/Sparkle-LICENSE.txt"
codesign --verify --deep --strict --all-architectures "$framework"

# SwiftPM also searches the build tree. Load Sparkle from the signed bundle.
paths=$(otool -l "$exe" | awk '/cmd LC_RPATH/ {getline; getline; sub(/^ *path /,""); sub(/ \(offset .*/,""); print}' | sort -u)
changes=(-add_rpath @executable_path/../Frameworks)
while IFS= read -r path; do
  if [[ -n $path && $path != /usr/lib/swift ]]; then
    changes+=(-delete_rpath "$path")
  fi
done <<< "$paths"
install_name_tool "${changes[@]}" "$exe"

if [[ $# == 2 ]]; then
  lipo "$cli" -verify_arch arm64
  lipo "$cli" -verify_arch x86_64
  lipo "$exe" -verify_arch arm64
  lipo "$exe" -verify_arch x86_64
  lipo "$framework/Sparkle" -verify_arch arm64
  lipo "$framework/Sparkle" -verify_arch x86_64
  exit 0
fi

# Replace only the linker signature in the fresh staging bundle.
codesign -f --sign - "$app"
codesign --verify --deep --strict "$app"
if [[ -e .build/Memento.app ]]; then
  mv .build/Memento.app "$stage/previous.app"
fi
mv "$app" .build/Memento.app
echo "Built .build/Memento.app"

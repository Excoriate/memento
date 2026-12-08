#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

identity=${MEMENTO_SIGN_IDENTITY:-}
if [[ $# == 1 && $1 == --adhoc ]]; then
  identity=-
elif [[ $# != 0 || $identity != "Developer ID Application: "?* ]]; then
  echo "Usage: bash scripts/release.sh [--adhoc]" >&2
  echo "Set MEMENTO_SIGN_IDENTITY to the full Developer ID Application certificate name. See RELEASING.md." >&2
  exit 2
fi

mkdir -p .build
stage=$(mktemp -d "$PWD/.build/release.XXXXXXXX")
echo "Release workspace: $stage"
swift test --disable-automatic-resolution
bash scripts/build.sh --universal "$stage"
repo=$PWD
cd "$stage"
app=Memento.app
# Replace the linker's signature only in this newly assembled bundle.
if [[ $identity == - ]]; then
  # The linker debug map embeds absolute checkout paths. Strip it before signing.
  xcrun strip -S "$app/Contents/MacOS/Memento"
  codesign -f --sign - --timestamp=none "$app"
  codesign --verify --deep --strict --all-architectures "$app"

  mkdir image candidate mounted
  mv "$app" image/
  ln -s /Applications image/Applications
  cp "$repo/scripts/finder-layout.bin" image/.DS_Store
  dmg=candidate/Memento.dmg
  hdiutil create -fs HFS+ -format UDZO -volname "Drag Memento to Applications" \
    -srcfolder image -nospotlight "$dmg"
  hdiutil verify "$dmg"
  hdiutil attach -readonly -nobrowse -mountpoint "$stage/mounted" "$dmg"
  trap 'hdiutil detach "$stage/mounted"' EXIT
  [[ $(readlink mounted/Applications) == /Applications ]]
  cmp image/.DS_Store mounted/.DS_Store
  diff -r --no-dereference "image/$app" "mounted/$app"
  codesign --verify --deep --strict --all-architectures "mounted/$app"
  lipo "mounted/$app/Contents/MacOS/Memento" -verify_arch arm64
  lipo "mounted/$app/Contents/MacOS/Memento" -verify_arch x86_64
  hdiutil detach "$stage/mounted"
  trap - EXIT

  (cd candidate && shasum -a 256 Memento.dmg > Memento.dmg.sha256 &&
    shasum -a 256 -c Memento.dmg.sha256)
  # Sign the final bytes. A versioned URL keeps cached feeds tied to their DMG.
  info="image/$app/Contents/Info.plist"
  version=$(plutil -extract CFBundleShortVersionString raw "$info")
  "$repo/.build/artifacts/sparkle/Sparkle/bin/generate_appcast" \
    --account io.github.excoriate.Memento \
    --download-url-prefix "https://github.com/Excoriate/memento/releases/download/v$version/" \
    "$stage/candidate"
  python3 "$repo/scripts/verify_update.py" "$info" candidate
  mv candidate assets
  echo "Ad hoc signed, not notarized. Test the download before publishing: $stage/assets"
  exit 0
fi

# Keep notarized installations off the ad hoc update channel.
plutil -remove SUFeedURL "$app/Contents/Info.plist"
codesign -f --sign "$identity" --options runtime --timestamp "$app/Contents/Helpers/memento"
# Hardened library validation requires the framework to share our Team ID.
codesign -f --sign "$identity" --options runtime --timestamp "$app/Contents/Frameworks/Sparkle.framework"
codesign -f --sign "$identity" --options runtime --timestamp "$app"
codesign --verify --deep --strict --all-architectures "$app"
codesign --display --verbose=4 "$app"

ditto -c -k --keepParent "$app" submission.zip
shasum -a 256 submission.zip > submission.zip.sha256
xcrun notarytool submit submission.zip --keychain-profile memento-notary \
  --wait --output-format json > submission.json
id=$(plutil -extract id raw submission.json)
status=$(plutil -extract status raw submission.json)
echo "Apple submission $id: $status"
xcrun notarytool log "$id" --keychain-profile memento-notary notary-log.json
if [[ $status != Accepted ]]; then
  echo "Check $stage/notary-log.json" >&2
  exit 1
fi

xcrun stapler staple "$app"
mkdir candidate
ditto -c -k --keepParent "$app" candidate/Memento.zip
ditto -x -k candidate/Memento.zip extracted
installed="$stage/extracted/Memento.app"
cmp "$app/Contents/MacOS/Memento" "$installed/Contents/MacOS/Memento"
codesign --verify --deep --strict --all-architectures "$installed"
xcrun stapler validate "$installed"
spctl --assess --type execute --verbose=4 "$installed"
syspolicy_check distribution "$installed"

(cd candidate && shasum -a 256 Memento.zip > Memento.zip.sha256)
mv candidate assets
echo "Review $stage/notary-log.json and test the assets in $stage/assets before publishing."

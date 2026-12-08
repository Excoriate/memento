#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

identity=${MEMENTO_SIGN_IDENTITY:-}
if [[ $# != 0 || $identity != "Developer ID Application: "?* ]]; then
  echo "Set MEMENTO_SIGN_IDENTITY to the full Developer ID Application certificate name. See RELEASING.md." >&2
  exit 2
fi

mkdir -p .build
stage=$(mktemp -d "$PWD/.build/release.XXXXXXXX")
echo "Release workspace: $stage"
swift test
bash scripts/build.sh --universal "$stage"
cd "$stage"
app=Memento.app
# Replace the linker's signature only in this newly assembled bundle.
codesign -f --sign "$identity" --options runtime --timestamp "$app"
codesign --verify --strict --all-architectures "$app"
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
codesign --verify --strict --all-architectures "$installed"
xcrun stapler validate "$installed"
spctl --assess --type execute --verbose=4 "$installed"
syspolicy_check distribution "$installed"

(cd candidate && shasum -a 256 Memento.zip > Memento.zip.sha256)
mv candidate assets
echo "Review $stage/notary-log.json and test the assets in $stage/assets before publishing."

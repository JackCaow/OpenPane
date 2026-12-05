#!/usr/bin/env bash
set -euo pipefail

if [[ $# != 1 ]]; then
  echo "Usage: $0 <output directory>" >&2
  exit 2
fi

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
mkdir -p "$1"
output=$(cd -- "$1" && pwd -P)
build="$root/ios/build/sdk"

xcodegen generate --spec "$root/ios/project.yml"
xcodebuild -project "$root/ios/OpenPane.xcodeproj" -scheme OpenPaneDemo \
  -configuration Release -destination 'generic/platform=iOS' \
  -derivedDataPath "$build" CODE_SIGNING_ALLOWED=NO build

products="$build/Build/Products/Release-iphoneos"
for framework in OpenPaneRuntime OpenPane; do
  if [[ -e "$output/$framework.xcframework" || -e "$output/$framework.zip" ]]; then
    echo "Remove the previous $framework artifacts from the output directory first." >&2
    exit 2
  fi
  xcodebuild -create-xcframework -framework "$products/$framework.framework" \
    -output "$output/$framework.xcframework"
  ditto -c -k --keepParent "$output/$framework.xcframework" "$output/$framework.zip"
  zip -q -j "$output/$framework.zip" "$root/LICENSE" "$root/THIRD_PARTY_NOTICES.md"
done
if [[ -e "$output/OpenPaneCocoaPods.zip" ]]; then
  echo "Remove the previous CocoaPods archive from the output directory first." >&2
  exit 2
fi
(cd "$output" && zip -q -y -r OpenPaneCocoaPods.zip OpenPaneRuntime.xcframework OpenPane.xcframework)
zip -q -j "$output/OpenPaneCocoaPods.zip" "$root/LICENSE" "$root/THIRD_PARTY_NOTICES.md"

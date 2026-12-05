#!/usr/bin/env bash
set -euo pipefail

if [[ $# != 2 ]]; then
  echo "Usage: $0 <staged Android runtime> <output directory>" >&2
  exit 2
fi

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
runtime=$(cd -- "$1" && pwd -P)
mkdir -p "$2"
output=$(cd -- "$2" && pwd -P)
version=$(awk '$1 == "version:" {print $2}' "$root/flutter/packages/openpane/pubspec.yaml")

for notice in UPSTREAM-LICENSE.txt UPSTREAM-NOTICE.txt; do
  if [[ ! -s "$runtime/assets/libreofficekit/$notice" ]]; then
    echo "The staged runtime is missing $notice. Stage it from the LibreOffice source build." >&2
    exit 2
  fi
done
if [[ -e "$output/OpenPaneMaven.zip" || -e "$output/maven" ]]; then
  echo "Choose an empty Android output directory." >&2
  exit 2
fi

cd "$root/android"
./gradlew \
  :runtime:publishReleasePublicationToReleaseBundleRepository \
  :ffi:publishReleasePublicationToReleaseBundleRepository \
  :preview:publishReleasePublicationToReleaseBundleRepository \
  "-Popenpane.officeRuntime=$runtime" "-Popenpane.mavenDir=$output/maven" \
  "-Popenpane.version=$version"
(cd "$output/maven" && zip -q -r "$output/OpenPaneMaven.zip" io)
zip -q -j "$output/OpenPaneMaven.zip" "$root/LICENSE" "$root/THIRD_PARTY_NOTICES.md"

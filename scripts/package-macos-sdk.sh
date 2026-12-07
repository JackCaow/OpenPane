#!/usr/bin/env bash
set -euo pipefail

if (( $# != 2 )); then
  echo "Usage: $0 <built LibreOffice source> <new SDK output directory>" >&2
  exit 2
fi

repo_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
source_dir=$(cd -- "$1" && pwd -P)
runtime="$source_dir/instdir/LibreOffice.app"
if ! grep -Fxq '#define ENABLE_HEADLESS 1' "$source_dir/config_host/config_vclplug.h" ||
   ! grep -Fq 'On macOS only the headless SVP backend' "$source_dir/desktop/source/lib/init.cxx" ||
   [[ ! -f "$runtime/Contents/Frameworks/libmergedlo.dylib" ]]; then
  echo "Build the OpenPane macOS LibreOfficeKit runtime first." >&2
  exit 2
fi

mkdir -p "$(dirname -- "$2")"
output="$(cd -- "$(dirname -- "$2")" && pwd -P)/$(basename -- "$2")"
if [[ -e "$output" || -L "$output" ]]; then
  echo "SDK output already exists: $output" >&2
  exit 2
fi

stage=$(mktemp -d "$(dirname -- "$output")/.openpane-macos.XXXXXXXX")
trap 'rm -rf -- "$stage"' EXIT
bundle="$stage/OpenPaneLibreOffice.app"
ditto "$runtime" "$bundle"
frameworks="$bundle/Contents/Frameworks"
# LibreOffice's Fontconfig build records its staging directory in the dylib
# ID. Redirect both consumers to the bundled copy before signing.
fontconfig="libfontconfig.1.dylib"
fontconfig_id=$(xcrun otool -D "$frameworks/$fontconfig" | sed -n '2p')
if [[ $fontconfig_id == "$source_dir/"* ]]; then
  for library in libmergedlo.dylib libcairo-lo.2.dylib; do
    xcrun install_name_tool -change "$fontconfig_id" "@loader_path/$fontconfig" "$frameworks/$library"
  done
  xcrun install_name_tool -id "@loader_path/$fontconfig" "$frameworks/$fontconfig"
fi
PYTHONPATH="$repo_dir/scripts" python3 - "$bundle" <<'PY'
from pathlib import Path
import sys

from libreoffice_preview_config import apply_preview_config

apply_preview_config(Path(sys.argv[1]) / "Contents/Resources/registry/main.xcd")
PY

xcodegen generate --spec "$repo_dir/macos/project.yml"
build="$repo_dir/dist/macos-xcode"
xcodebuild -project "$repo_dir/macos/OpenPaneMacOS.xcodeproj" -scheme OpenPaneMacOS \
  -configuration Release -destination 'generic/platform=macOS' \
  -derivedDataPath "$build" OPENPANE_LOK_INCLUDE="$source_dir/include" CODE_SIGN_IDENTITY=- build
xcodebuild -create-xcframework \
  -framework "$build/Build/Products/Release/OpenPaneMacOS.framework" \
  -output "$stage/OpenPaneMacOS.xcframework"

# Distribution builds sign all nested code with the host application's identity.
codesign --force --deep --sign - "$bundle"
codesign --verify --deep --strict "$bundle"
cp "$repo_dir/LICENSE" "$repo_dir/THIRD_PARTY_NOTICES.md" "$stage/"
mv -- "$stage" "$output"

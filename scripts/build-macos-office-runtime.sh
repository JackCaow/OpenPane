#!/usr/bin/env bash
set -euo pipefail

if (( $# != 1 )) || [[ $(uname -sm) != "Darwin arm64" ]]; then
  echo "Usage on Apple Silicon: $0 <LibreOffice 26.2.7.3 source>" >&2
  exit 2
fi

script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
cd "$1"
export GIT_CEILING_DIRECTORIES="$(dirname "$PWD")"
if ! grep -Fq 'AC_INIT([LibreOffice],[26.2.7.3],' configure.ac; then
  echo "Expected a separate LibreOffice 26.2.7.3 source tree." >&2
  exit 2
fi

make_path=${GNUMAKE:-}
if [[ -z $make_path ]]; then
  make_path=$(command -v gmake) || {
    echo "Install GNU Make or set GNUMAKE to its executable path." >&2
    exit 2
  }
fi

patches=(
  libreofficekit-macos-tile-rendering.patch
  libreofficekit-pdf-tile-resolution.patch
  libreofficekit-writer-page-layout.patch
  libreofficekit-xlsx-pivot-cache.patch
)
for patch_name in "${patches[@]}"; do
  patch_path="$script_dir/$patch_name"
  if ! git apply --reverse --check "$patch_path" 2>/dev/null; then
    git apply "$patch_path"
  fi
done

# Do not link the packaged runtime against Homebrew libraries.
export PKG_CONFIG_LIBDIR="$PWD/.openpane-macos/pkgconfig"
unset PKG_CONFIG_PATH
mkdir -p "$PKG_CONFIG_LIBDIR"

jobs=${LIBREOFFICE_BUILD_JOBS:-$(sysctl -n hw.ncpu)}
MAKE="$make_path" GNUMAKE="$make_path" ./autogen.sh \
  --enable-release-build \
  --enable-headless \
  --enable-cairo-rgba \
  --enable-mergelibs \
  --disable-cups \
  --disable-database-connectivity \
  --disable-extensions \
  --disable-scripting \
  --disable-odk \
  --disable-online-update \
  --disable-python \
  --disable-sdremote \
  --without-help \
  --without-java \
  --without-package-format \
  --without-system-cairo \
  --without-system-fontconfig \
  --without-system-freetype \
  --with-fonts \
  --with-galleries=no \
  --with-templates=no \
  --with-parallelism="$jobs" \
  --with-macosx-version-min-required=11.0

"$make_path" -j"$jobs" build

#!/usr/bin/env bash
set -euo pipefail

if (( $# != 3 )); then
  echo "Usage: $0 <LibreOffice 26.2.7.3 source> <Android SDK> <Android NDK>" >&2
  exit 2
fi
if (( EUID == 0 )); then
  echo "Run the LibreOffice build as a regular user." >&2
  exit 2
fi

source_dir=$(cd "$1" && pwd -P)
sdk_dir=$(cd "$2" && pwd -P)
ndk_dir=$(cd "$3" && pwd -P)
android_api=29
jobs=${LIBREOFFICE_BUILD_JOBS:-4}
script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
make_path=${GNUMAKE:-}
if [[ -z $make_path ]] && ! make_path=$(command -v gmake) && ! make_path=$(command -v make); then
  echo "Install GNU Make 4.2 or later or set GNUMAKE to its executable path." >&2
  exit 2
fi

cd "$source_dir"
# Keep Git commands in an unpacked source tree from inheriting an outer repository.
export GIT_CEILING_DIRECTORIES="$(dirname "$source_dir")"
if ! grep -Fq 'AC_INIT([LibreOffice],[26.2.7.3],' configure.ac; then
  echo "Expected the LibreOffice 26.2.7.3 source tree." >&2
  exit 2
fi

patches=(
  libreofficekit-pdf-tile-resolution.patch
  libreofficekit-writer-page-layout.patch
  libreofficekit-xlsx-pivot-cache.patch
  libreofficekit-android-darwin.patch
)
for patch_name in "${patches[@]}"; do
  patch_path="$script_dir/$patch_name"
  if ! git apply --reverse --check "$patch_path" 2>/dev/null; then
    git apply "$patch_path"
  fi
done

if [[ -f config_host.mk ]]; then
  previous_api=$(awk -F= '/^export ANDROID_API_LEVEL=/ { print $2 }' config_host.mk)
  if [[ -n "$previous_api" && "$previous_api" != "$android_api" ]]; then
    # gbuild does not invalidate existing Android objects when this flag changes.
    "$make_path" clean-host
    "$make_path" -C android/source clean
  fi
fi

if [[ $(uname -s) == Darwin && -z ${PKG_CONFIG_FOR_BUILD:-} ]] && pkg_config=$(command -v pkg-config); then
  # Prevent the macOS host build from linking Homebrew packages into its build tools.
  tools_dir="$PWD/.openpane-android"
  mkdir -p "$tools_dir/pkgconfig"
  PKG_CONFIG_FOR_BUILD="$tools_dir/pkg-config"
  {
    printf '%s\n' '#!/usr/bin/env bash' 'unset PKG_CONFIG_PATH'
    printf 'export PKG_CONFIG_LIBDIR=%q\n' "$tools_dir/pkgconfig"
    printf 'exec %q "$@"\n' "$pkg_config"
  } > "$PKG_CONFIG_FOR_BUILD"
  chmod +x "$PKG_CONFIG_FOR_BUILD"
  export PKG_CONFIG_FOR_BUILD
fi

MAKE="$make_path" GNUMAKE="$make_path" ./autogen.sh \
  --with-distro=LibreOfficeAndroidAarch64 \
  --with-android-sdk="$sdk_dir" \
  --with-android-ndk="$ndk_dir" \
  --with-android-api-level="$android_api" \
  --with-parallelism="$jobs" \
  --enable-release-build \
  --disable-android-editing \
  --disable-database-connectivity \
  --disable-extensions \
  --disable-scripting \
  --with-galleries=no \
  --with-templates=no

"$make_path" -j"$jobs"

# Generate the runtime assets without compiling the Android Viewer's Java UI.
android/gradlew -p android :source:createRCfiles :source:createStrippedConfigMain :source:createStrippedConfigRegistry

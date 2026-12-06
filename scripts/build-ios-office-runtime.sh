#!/usr/bin/env bash
set -euo pipefail

if (( $# < 1 || $# > 2 )) || [[ $# == 2 && $2 != --full-runtime ]]; then
  echo "Usage: $0 <LibreOffice 26.2.7.3 source> [--full-runtime]" >&2
  exit 2
fi

profile=${2:-}

script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
cd "$1"
if ! grep -Fq 'AC_INIT([LibreOffice],[26.2.7.3],' configure.ac; then
  echo "Expected the LibreOffice 26.2.7.3 source tree." >&2
  exit 2
fi
make_path=${GNUMAKE:-}
if [[ -z $make_path ]] && ! make_path=$(command -v gmake); then
  echo "Install GNU Make or set GNUMAKE to its executable path." >&2
  exit 2
fi

if [[ -f config_host.mk ]] && ! grep -Eq '^export CC=.*-miphoneos-version-min=15\.0([[:space:]]|$)' config_host.mk; then
  # Changing the deployment target also changes which SDK symbols objects may reference.
  "$make_path" clean-host
fi

python3 - <<'PY'
from pathlib import Path


def replace_once(path, original, replacement):
    text = path.read_text(encoding="utf-8")
    if text.count(replacement) == 1:
        return
    if text.count(original) != 1:
        raise SystemExit(f"Unexpected {path} content: {original}")
    path.write_text(text.replace(original, replacement), encoding="utf-8")


# Match the OpenPane deployment target on current iPhoneOS SDKs.
configure = Path("configure.ac")
deployment_flag = "versionmin=-miphoneos-version-min="
previous = "17.0" if deployment_flag + "17.0" in configure.read_text(encoding="utf-8") else "14.5"
replace_once(configure, deployment_flag + previous, deployment_flag + "15.0")

# This build embeds the read-only renderer, so it does not need the iOS app's
# database connectivity. The configure flag still retains the shared UNO core.
replace_once(Path("configure.ac"),
             'else\n    if test "$_os" = iOS; then\n'
             "        AC_MSG_ERROR([Presumably can't disable DB connectivity on iOS.])\n"
             "    fi\n"
             "    disable_database_connectivity_dependencies\n",
             "else\n    disable_database_connectivity_dependencies\n")

# The iOS distro disables OpenSSL. curl requires an explicit TLS selection.
curl = Path("external/curl/ExternalProject_curl.mk")
openssl = '$(if $(ENABLE_OPENSSL),--with-openssl$(if $(SYSTEM_OPENSSL),,="$(gb_UnpackedTarball_workdir)/openssl"))'
replace_once(curl, openssl, openssl[:-1] + ",--without-ssl)")
replace_once(curl,
             "$(if $(filter iOS MACOSX,$(OS)),--with-apple-sectrust)",
             "$(if $(and $(ENABLE_OPENSSL),$(filter iOS MACOSX,$(OS))),--with-apple-sectrust)")

# Expat must use an iOS entropy provider and compile the matching source file.
expat = Path("external/expat")
replace_once(expat / "ExternalProject_expat.mk",
             "--without-arc4random --without-arc4random-buf",
             "--without-arc4random \\\n\t\t\t$(if $(filter iOS,$(OS)),--with-arc4random-buf,--without-arc4random-buf)")
getrandom = "else\n$(eval $(call gb_StaticLibrary_add_generated_cobjects,expat,\\\n\tUnpackedTarball/expat/lib/random_getrandom"
arc4random = (
    "else ifeq ($(OS),iOS)\n"
    "$(eval $(call gb_StaticLibrary_add_generated_cobjects,expat,\\\n"
    "\tUnpackedTarball/expat/lib/random_arc4random_buf \\\n"
    "))\n"
)
replace_once(expat / "StaticLibrary_expat.mk", getrandom, arc4random + getrandom)

# Link the ARM64 NSS AES-GCM objects alongside the other Darwin objects.
nss_objects = '\toslibs="$oslibs $WORKDIR/UnpackedTarball/nss/nss/lib/freebl/out/Darwin_SINGLE_SHLIB/*.o"'
slothy_objects = nss_objects.replace("SHLIB/*.o", "SHLIB/aarch64-gcm-slothy/*.o")
replace_once(Path("bin/lo-all-static-libs"), nss_objects, nss_objects + "\n" + slothy_objects)
PY

# Apply the iOS renderer and shared document preview changes.
patches=(
  libreofficekit-ios-quartz.patch
  libreofficekit-ios-coretext-fonts.patch
  libreofficekit-ios-symbol-encoding.patch
  libreofficekit-ios-resource-bundle.patch
  libreofficekit-pdf-tile-resolution.patch
  libreofficekit-writer-page-layout.patch
  libreofficekit-xlsx-pivot-cache.patch
)
for patch_name in "${patches[@]}"; do
  if ! git apply --reverse --check "$script_dir/$patch_name" 2>/dev/null; then
    git apply "$script_dir/$patch_name"
  fi
done

jobs=${LIBREOFFICE_BUILD_JOBS:-4}
if [[ -z ${PKG_CONFIG_FOR_BUILD:-} ]]; then
  # Cross builds should not pick up the host's Homebrew package directories.
  pkg_config=$(command -v pkg-config)
  tools_dir="$PWD/.openpane-ios"
  mkdir -p "$tools_dir/pkgconfig"
  PKG_CONFIG_FOR_BUILD="$tools_dir/pkg-config"
  {
    printf '%s\n' '#!/usr/bin/env bash' 'unset PKG_CONFIG_PATH'
    printf 'export PKG_CONFIG_LIBDIR=%q\n' "$tools_dir/pkgconfig"
    printf 'exec %q "$@"\n' "$pkg_config"
  } > "$PKG_CONFIG_FOR_BUILD"
  chmod +x "$PKG_CONFIG_FOR_BUILD"
fi
export PKG_CONFIG_FOR_BUILD
set -- --with-distro=LibreOfficeiOS --enable-release-build --with-parallelism="$jobs"
if [[ $profile != --full-runtime ]]; then
  set -- "$@" --disable-database-connectivity --disable-scripting --with-galleries=no --with-templates=no
fi
MAKE="$make_path" GNUMAKE="$make_path" ./autogen.sh "$@"
"$make_path" -j"$jobs"

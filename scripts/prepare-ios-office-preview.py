"""Stage the pinned iPhoneOS LibreOfficeKit build for OpenPane."""

import argparse
from pathlib import Path
import shutil
import tempfile

from libreoffice_preview_config import apply_preview_config

RESOURCES = (
    "rc", "fundamentalrc", "unorc", "udkapi.rdb", "offapi.rdb", "oovbaapi.rdb",
    "services.rdb", "services", "program", "share",
)
PREVIEW_FEATURES = (
    "#define HAVE_FEATURE_DBCONNECTIVITY 0",
    "#define HAVE_FEATURE_SCRIPTING 0",
)
RUNTIME_CONFIG = """\
GCC_PREPROCESSOR_DEFINITIONS[sdk=iphoneos*] = $(inherited) OPENPANE_LIBREOFFICE_ENABLED=1
HEADER_SEARCH_PATHS[sdk=iphoneos*] = $(inherited) "$(SRCROOT)/Runtime/Headers" "$(SRCROOT)/Runtime/Config" "$(SRCROOT)/Runtime/Registration"
OTHER_LDFLAGS[sdk=iphoneos*] = $(inherited) -filelist "$(SRCROOT)/Runtime/StaticLibraries.txt" -lc++ -lz -liconv -lsqlite3 -framework CoreFoundation -framework CoreGraphics -framework CoreText -framework Foundation -framework MobileCoreServices -framework UIKit
"""


def preview_resource_exclusions(directory: str, names: list[str]) -> list[str]:
    path = Path(directory)
    if path.name == "share":
        return [name for name in names if name == "template"]
    if path.name == "gallery" and path.parent.name == "share":
        # Keep built-in bitmap bullets and their catalog for existing lists.
        return [name for name in names if Path(name).stem != "bullets"]
    if path.name == "soffice.cfg":
        return [name for name in names if name == "dbaccess"]
    return []


def stage(source: Path, output: Path) -> None:
    release = (source / "configure.ac").read_text(encoding="utf-8")
    config = (source / "config_host.mk").read_text(encoding="utf-8")
    if "AC_INIT([LibreOffice],[26.2.7.3]," not in release:
        raise ValueError("Expected the LibreOffice 26.2.7.3 source tree")
    settings = dict(
        line.removeprefix("export ").split("=", 1)
        for line in config.splitlines()
        if line.startswith("export ") and "=" in line
    )
    compiler = settings.get("CC", "")
    if settings.get("OS") != "iOS" or "/iPhoneOS.platform/" not in compiler:
        raise ValueError("Expected an iPhoneOS build, including device ARM64 libraries")
    if settings.get("CPUNAME") != "AARCH64":
        raise ValueError("Expected the iPhoneOS ARM64 build")
    if "-miphoneos-version-min=15.0" not in compiler.split():
        raise ValueError("Build the iPhoneOS runtime for iOS 15.0 before staging it")

    features = (source / "config_host/config_features.h").read_text(encoding="utf-8").splitlines()
    trim_resources = all(feature in features for feature in PREVIEW_FEATURES)
    generated = source / "workdir/CustomTarget/ios"
    resources = generated / "resources"
    icu_data = list(resources.glob("icudt*l.dat"))
    if len(icu_data) != 1:
        raise ValueError("Expected one upstream iOS ICU data file")
    library_paths = []
    for entry in (generated / "ios-all-static-libs.list").read_text(encoding="utf-8").splitlines():
        if not entry:
            continue
        library = Path(entry)
        if not library.is_file():
            # The upstream list retains unmatched shell globs for optional libraries.
            if "*" in entry or "?" in entry:
                continue
            raise FileNotFoundError(library)
        library_paths.append(str(library.resolve()))
    if not library_paths:
        raise ValueError("The iOS static library list is empty")

    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=output.parent) as scratch:
        runtime = Path(scratch) / "OfficePreviewKit"
        target = runtime / "Resources"
        target.mkdir(parents=True)
        for name in RESOURCES:
            path = resources / name
            if path.is_dir():
                shutil.copytree(path, target / name,
                                ignore=preview_resource_exclusions if trim_resources and name == "share" else None)
            else:
                shutil.copy2(path, target / name)
        shutil.copy2(icu_data[0], target / "ICU.dat")
        apply_preview_config(target / "share/registry/main.xcd")
        (runtime / "Headers").symlink_to(source / "include", target_is_directory=True)
        (runtime / "Config").symlink_to(source / "config_host", target_is_directory=True)
        (runtime / "Registration").mkdir()
        shutil.copy2(generated / "native-code.h", runtime / "Registration/native-code.h")
        (runtime / "StaticLibraries.txt").write_text("\n".join(library_paths) + "\n", encoding="utf-8")
        (runtime / "Runtime.xcconfig").write_text(RUNTIME_CONFIG, encoding="utf-8")

        notices = ["LibreOfficeKit for iPhoneOS, version 26.2.7.3",
                   "Source: https://github.com/LibreOffice/core/tree/libreoffice-26.2.7.3",
                   "Upstream notices: https://www.libreoffice.org/about-us/licenses", ""]
        for name in ("LICENSE", "NOTICE"):
            path = source / "instdir" / name
            if path.is_file():
                notices.append(path.read_text(encoding="utf-8"))
        notices.append(Path(__file__).with_name("libreofficekit-MPL-2.0.txt").read_text(encoding="utf-8"))
        (target / "OfficePreviewLicense.txt").write_text("\n".join(notices), encoding="utf-8")
        runtime.rename(output)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path, help="Built LibreOffice 26.2.7.3 iPhoneOS source tree")
    parser.add_argument(
        "output", type=Path, nargs="?",
        default=Path(__file__).resolve().parents[1] / "ios/Runtime",
        help="New iOS runtime directory",
    )
    args = parser.parse_args()
    if args.output.exists() or args.output.is_symlink():
        parser.error("the output directory must not exist")
    stage(args.source.resolve(), args.output.resolve())


if __name__ == "__main__":
    main()

"""Check the prepared artifacts against the SDK manifests before publishing."""

import argparse
import hashlib
from io import BytesIO
import plistlib
from pathlib import Path
import re
from xml.etree import ElementTree
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[1]
MACOS_ARCHIVE = "OpenPaneMacOSCocoaPods.zip"
ARTIFACTS = (
    "OpenPane.zip", "OpenPaneRuntime.zip", "OpenPaneCocoaPods.zip", "OpenPaneMaven.zip", MACOS_ARCHIVE,
)


def sha256(path: Path) -> str:
    with path.open("rb") as source:
        return hashlib.file_digest(source, "sha256").hexdigest()


def verify_notices(archive: ZipFile) -> None:
    for name in ("LICENSE", "THIRD_PARTY_NOTICES.md"):
        archive.getinfo(name)


def verify(directory: Path, version: str) -> None:
    pubspec = (ROOT / "flutter/packages/openpane/pubspec.yaml").read_text()
    if re.search(r"^version: (.+)$", pubspec, re.M).group(1) != version:
        raise ValueError("The release tag must match the Flutter package version.")
    hashes = dict(reversed(line.split()) for line in (directory / "SHA256SUMS").read_text().splitlines())
    if set(hashes) != set(ARTIFACTS):
        raise ValueError("The prepared bundle must list the five release archive checksums.")
    if set(directory.glob("*.zip")) != {directory / name for name in ARTIFACTS}:
        raise ValueError("The prepared bundle must contain only the five expected ZIP archives.")
    for name in ARTIFACTS:
        if sha256(directory / name) != hashes[name]:
            raise ValueError(f"Checksum mismatch for {name}.")

    for manifest, release_url_suffix, archives in (
        ("Package.swift", f'/download/v{version}"', ("OpenPane.zip", "OpenPaneRuntime.zip")),
        (
            "flutter/packages/openpane/ios/openpane/Package.swift",
            f'/download/v{version}/OpenPaneRuntime.zip"',
            ("OpenPaneRuntime.zip",),
        ),
    ):
        contents = (ROOT / manifest).read_text()
        if release_url_suffix not in contents or any(hashes[name] not in contents for name in archives):
            raise ValueError(f"{manifest} does not match the Apple release artifacts.")
    for manifest, archive in (
        ("OpenPane.podspec", "OpenPaneCocoaPods.zip"),
        ("OpenPaneMacOS.podspec", MACOS_ARCHIVE),
    ):
        contents = (ROOT / manifest).read_text()
        version_line = f"  s.version = '{version}'"
        if version_line not in contents.splitlines() or hashes[archive] not in contents:
            raise ValueError(f"{manifest} must match the release version and archive checksum.")
    android_plugin = (ROOT / "flutter/packages/openpane/android/build.gradle").read_text()
    if f'version = "{version}"' not in android_plugin:
        raise ValueError("The Flutter Android dependency does not match the release version.")

    for archive, platform, frameworks in (
        ("OpenPane.zip", "ios", ("OpenPane",)),
        ("OpenPaneRuntime.zip", "ios", ("OpenPaneRuntime",)),
        ("OpenPaneCocoaPods.zip", "ios", ("OpenPane", "OpenPaneRuntime")),
        (MACOS_ARCHIVE, "macos", ("OpenPaneMacOS",)),
    ):
        with ZipFile(directory / archive) as apple:
            verify_notices(apple)
            for name in frameworks:
                xcframework = f"{name}.xcframework"
                plist = plistlib.loads(apple.read(f"{xcframework}/Info.plist"))
                library, = plist["AvailableLibraries"]
                if library["SupportedPlatform"] != platform or library["SupportedArchitectures"] != ["arm64"]:
                    raise ValueError(f"{archive} must contain a {platform} ARM64 framework.")
                slice_path = f"{xcframework}/{library['LibraryIdentifier']}"
                binary_path = f"{slice_path}/{library['BinaryPath']}"
                apple.getinfo(binary_path)
                if name == "OpenPane" and b"_op_ios_runtime_available\x00" not in apple.read(binary_path):
                    raise ValueError(f"{archive} contains an OpenPane framework built without the iOS LibreOfficeKit bridge.")
                if name == "OpenPaneRuntime":
                    for resource in ("ICU.dat", "OfficePreviewLicense.txt", "offapi.rdb"):
                        apple.getinfo(f"{slice_path}/{library['LibraryPath']}/{resource}")
            if platform == "macos":
                for path in (
                    "Info.plist",
                    "Frameworks/libmergedlo.dylib",
                    "Resources/types/offapi.rdb",
                    "Resources/LICENSE",
                    "Resources/NOTICE",
                ):
                    apple.getinfo(f"OpenPaneLibreOffice.app/Contents/{path}")

    with ZipFile(directory / "OpenPaneMaven.zip") as maven:
        verify_notices(maven)
        for module in ("runtime", "ffi", "preview"):
            coordinate = f"io/github/jackcaow/openpane-{module}/{version}/openpane-{module}-{version}"
            for extension in (".pom", ".aar", "-sources.jar", "-javadoc.jar"):
                maven.getinfo(coordinate + extension)
            if module == "runtime":
                with ZipFile(BytesIO(maven.read(coordinate + ".aar"))) as runtime:
                    runtime.getinfo("jni/arm64-v8a/liblo-native-code.so")
                    for notice in ("UPSTREAM-LICENSE.txt", "UPSTREAM-NOTICE.txt"):
                        runtime.getinfo(f"assets/libreofficekit/{notice}")
            else:
                pom = ElementTree.fromstring(maven.read(coordinate + ".pom"))
                dependencies = pom.findall("./{*}dependencies/{*}dependency")
                if not any(
                    item.findtext("{*}artifactId") == "openpane-runtime"
                    and item.findtext("{*}version") == version
                    for item in dependencies
                ):
                    raise ValueError(f"The {module} AAR must use the matching runtime.")
    print(f"Verified five OpenPane {version} release archives for iOS, macOS and Android.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    parser.add_argument("version")
    args = parser.parse_args()
    verify(args.directory, args.version)

"""Prepare an Android ARM64 LibreOfficeKit runtime for OpenPane."""

import argparse
import hashlib
from pathlib import Path, PurePosixPath
import shutil
import struct
import tempfile
from zipfile import ZipFile

from libreoffice_preview_config import apply_preview_config

APK_SHA256 = "e921bfb14170824572eb1e33643538803681226427948c245084f5e6356c3775"
APK_URL = "https://f-droid.org/repo/org.documentfoundation.libreoffice_135.apk"
SOURCE_TAG = "libreoffice-26.2.7.3"
RUNTIME_ASSET_GROUPS = ("program", "share", "unpack")
NOTICES = """LibreOfficeKit for Android, version 26.2.7.3, arm64-v8a
Copyright The Document Foundation and LibreOffice contributors
License: MPL-2.0. See MPL-2.0.txt.
Upstream license notices: https://www.libreoffice.org/about-us/licenses
OpenPane packaging: packaged runtime, JNI bindings, and disabled active content defaults.
"""
UPSTREAM_APK_NOTICES = """\
Original APK: https://f-droid.org/repo/org.documentfoundation.libreoffice_135.apk
Corresponding source: https://f-droid.org/repo/org.documentfoundation.libreoffice_135_src.tar.gz
Build log: https://f-droid.org/repo/org.documentfoundation.libreoffice_135.log.gz
"""


def android_api_level(library: Path) -> int:
    with library.open("rb") as source:
        header = source.read(64)
        if (
            len(header) != 64
            or header[:6] != b"\x7fELF\x02\x01"
            or struct.unpack_from("<H", header, 18)[0] != 183
        ):
            raise ValueError("liblo-native-code.so is not an Android ARM64 ELF library")
        program_offset = struct.unpack_from("<Q", header, 32)[0]
        entry_size, entry_count = struct.unpack_from("<HH", header, 54)
        if entry_size != 56:
            raise ValueError("Invalid ELF64 program header size")
        for index in range(entry_count):
            source.seek(program_offset + index * entry_size)
            program = source.read(entry_size)
            if len(program) != entry_size:
                raise ValueError("Truncated ELF64 program header")
            kind, _, offset, _, _, size, _, _ = struct.unpack("<IIQQQQQQ", program)
            if kind != 4 or size > 1024 * 1024:  # PT_NOTE
                continue
            source.seek(offset)
            notes = source.read(size)
            position = 0
            while position + 12 <= len(notes):
                name_size, descriptor_size, note_type = struct.unpack_from("<III", notes, position)
                name_start = position + 12
                descriptor_start = name_start + ((name_size + 3) & ~3)
                position = descriptor_start + ((descriptor_size + 3) & ~3)
                if (
                    notes[name_start : name_start + name_size] == b"Android\0"
                    and note_type == 1  # NT_ANDROID_TYPE_IDENT
                    and descriptor_size >= 4
                    and descriptor_start + descriptor_size <= len(notes)
                ):
                    return struct.unpack_from("<I", notes, descriptor_start)[0]
    raise ValueError("liblo-native-code.so is missing its Android API-level note")


def extract_runtime(archive_path: Path, directory: Path) -> None:
    with ZipFile(archive_path) as archive:
        for entry in archive.infolist():
            parts = PurePosixPath(entry.filename).parts
            if entry.is_dir() or ".." in parts:
                continue
            if len(parts) >= 3 and parts[0] == "assets" and parts[1] in RUNTIME_ASSET_GROUPS:
                relative = Path(*parts)
            elif len(parts) == 3 and parts[:2] == ("lib", "arm64-v8a") and parts[-1].endswith(".so"):
                relative = Path("jniLibs", *parts[1:])
            else:
                continue
            output = directory / relative
            output.parent.mkdir(parents=True, exist_ok=True)
            with archive.open(entry) as source, output.open("wb") as target:
                shutil.copyfileobj(source, target)


def copy_source_runtime(source: Path, directory: Path) -> None:
    viewer = source / "android/source"
    for assets in (viewer / "assets", viewer / "assets_strippedUI"):
        for group in RUNTIME_ASSET_GROUPS:
            source_group = assets / group
            if source_group.is_dir():
                shutil.copytree(source_group, directory / "assets" / group, dirs_exist_ok=True)

    libraries = directory / "jniLibs/arm64-v8a"
    libraries.mkdir(parents=True)
    for library in (source / "android/jniLibs/arm64-v8a").glob("*.so"):
        shutil.copy2(library, libraries)


def finish_runtime(directory: Path, provenance: str) -> None:
    library = directory / "jniLibs/arm64-v8a/liblo-native-code.so"
    api_level = android_api_level(library)
    apply_preview_config(directory / "assets/share/registry/main.xcd")

    notices = directory / "assets/libreofficekit"
    notices.mkdir()
    (notices / "NOTICE.txt").write_text(
        NOTICES + f"Android API level: {api_level}\n" + provenance,
        encoding="utf-8",
    )
    shutil.copyfile(Path(__file__).with_name("libreofficekit-MPL-2.0.txt"), notices / "MPL-2.0.txt")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("input", type=Path, help=f"ARM64 APK from {APK_URL}, local Viewer APK, or configured source build directory")
    parser.add_argument("output", type=Path, help="New runtime directory")
    parser.add_argument("--samples", type=Path, help="Optional directory with Word.docx, Excel.xlsx and PowerPoint.pptx")
    parser.add_argument(
        "--source-build-sha256",
        help=f"SHA-256 of a local Android Viewer APK built from the {SOURCE_TAG} source tag",
    )
    args = parser.parse_args()
    if args.output.exists():
        parser.error("the output directory must not exist")
    source_tree = args.input.is_dir()
    provenance = f"Source tag: https://github.com/LibreOffice/core/tree/{SOURCE_TAG}\n"
    if source_tree:
        if args.source_build_sha256:
            parser.error("--source-build-sha256 applies to Viewer APK inputs")
        library = args.input / "android/jniLibs/arm64-v8a/liblo-native-code.so"
        registry = args.input / "android/source/assets_strippedUI/share/registry/main.xcd"
        unpacked = args.input / "android/source/assets/unpack/program/udkapi.rdb"
        upstream_license = args.input / "instdir/LICENSE"
        upstream_notice = args.input / "instdir/NOTICE"
        if not all(path.is_file() for path in (library, registry, unpacked, upstream_license, upstream_notice)):
            parser.error("the source tree is missing its native runtime, generated Android assets, or license files")
        with library.open("rb") as binary:
            provenance += f"Locally built liblo-native-code.so SHA-256: {hashlib.file_digest(binary, 'sha256').hexdigest()}\n"
        provenance += "Build-specific third-party terms and attributions: UPSTREAM-LICENSE.txt and UPSTREAM-NOTICE.txt.\n"
    else:
        expected = args.source_build_sha256 or APK_SHA256
        with args.input.open("rb") as source:
            if hashlib.file_digest(source, "sha256").hexdigest() != expected:
                parser.error("the APK does not match the expected LibreOfficeKit SHA-256")
        provenance += (
            f"Locally built Android Viewer APK SHA-256: {expected}\n"
            if args.source_build_sha256
            else UPSTREAM_APK_NOTICES
        )

    args.output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=args.output.parent) as temporary:
        runtime = Path(temporary) / "runtime"
        if source_tree:
            copy_source_runtime(args.input, runtime)
        else:
            extract_runtime(args.input, runtime)
        finish_runtime(runtime, provenance)
        if source_tree:
            notices = runtime / "assets/libreofficekit"
            shutil.copyfile(upstream_license, notices / "UPSTREAM-LICENSE.txt")
            shutil.copyfile(upstream_notice, notices / "UPSTREAM-NOTICE.txt")
        if args.samples is not None:
            samples = runtime / "assets/office-preview-samples"
            samples.mkdir()
            for name in ("Word.docx", "Excel.xlsx", "PowerPoint.pptx"):
                shutil.copyfile(args.samples / name, samples / name)
        runtime.rename(args.output)


if __name__ == "__main__":
    main()

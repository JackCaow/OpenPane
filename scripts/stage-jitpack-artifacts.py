"""Install the prebuilt Android AARs at the JitPack Maven coordinates."""

import argparse
import os
from pathlib import Path
import shutil
from xml.etree import ElementTree as ET
from zipfile import ZipFile

MAVEN_NAMESPACE = "http://maven.apache.org/POM/4.0.0"
JITPACK_GROUP = "com.github.JackCaow.OpenPane"
MODULES = ("openpane-runtime", "openpane-ffi", "openpane-preview")
ET.register_namespace("", MAVEN_NAMESPACE)


def coordinate_element(name: str) -> str:
    return "{{{}}}{}".format(MAVEN_NAMESPACE, name)


def stage(archive_path: Path, repository: Path, tag: str) -> None:
    version = tag[1:]
    # JitPack's default image can provide Python 3.5.
    with ZipFile(str(archive_path)) as archive:
        for module in MODULES:
            original = "io/github/jackcaow/{0}/{1}/{0}-{1}".format(module, version)
            output = repository / "com/github/JackCaow/OpenPane" / module / tag
            os.makedirs(str(output), exist_ok=True)
            artifact = "{}-{}".format(module, tag)
            for suffix in (".aar", "-sources.jar", "-javadoc.jar"):
                with archive.open(original + suffix) as source, (output / (artifact + suffix)).open("wb") as target:
                    shutil.copyfileobj(source, target)

            # Read the original POM without its marker for the original Gradle module metadata.
            pom = ET.fromstring(archive.read(original + ".pom"))
            group_id = coordinate_element("groupId")
            version_id = coordinate_element("version")
            pom.find(group_id).text = JITPACK_GROUP
            pom.find(version_id).text = tag
            for dependency in pom.iter(coordinate_element("dependency")):
                if dependency.findtext(group_id) == "io.github.jackcaow":
                    dependency.find(group_id).text = JITPACK_GROUP
                    dependency.find(version_id).text = tag
            with (output / (artifact + ".pom")).open("wb") as target:
                ET.ElementTree(pom).write(target, encoding="utf-8", xml_declaration=True)
            print("Staged {}:{}:{}".format(JITPACK_GROUP, module, tag))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path)
    parser.add_argument("repository", type=Path)
    parser.add_argument("tag")
    args = parser.parse_args()
    stage(args.archive, args.repository, args.tag)

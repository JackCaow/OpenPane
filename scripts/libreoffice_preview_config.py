"""Apply the read-only preview policy to the bundled LibreOffice registry."""

from pathlib import Path
import re
import xml.etree.ElementTree as ET


def apply_preview_config(registry: Path) -> None:
    config = registry.read_text(encoding="utf-8")
    # Regular OOXML charts use an internal OLE class. Block unsafe entry paths
    # without disabling the internal chart implementation.
    settings = {
        "DisableMacrosExecution": "true",
        "BlockUntrustedRefererLinks": "true",
        # Writer's nonprinting layout guides are separate from document borders.
        "ShowBoundaries": "false",
    }
    for name, value in settings.items():
        pattern = (
            rf'(<prop\b[^>]*\s(?:[\w.-]+:)?name="{name}"[^>]*>'
            r'(?:(?!</prop>).)*?<value[^>]*>\s*)(?:false|true)(\s*</value>)'
        )
        config, count = re.subn(pattern, rf"\g<1>{value}\g<2>", config, flags=re.DOTALL)
        if count != 1:
            raise ValueError(f"Unexpected LibreOffice registry definition for {name}")
    ET.fromstring(config)
    registry.write_text(config, encoding="utf-8")

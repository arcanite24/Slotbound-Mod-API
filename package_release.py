"""Package the native launcher built by CI."""
from pathlib import Path
import sys
import zipfile

platform = sys.argv[1]
launcher = "SlotboundMods.exe" if platform == "Windows" else "SlotboundMods"
with zipfile.ZipFile(f"Slotbound-Mod-API-{platform}.zip", "w", zipfile.ZIP_DEFLATED) as archive:
    root = "Slotbound-Mod-API/"
    archive.write(Path("dist") / launcher, root + launcher)
    for path in ("README.md", "PACKER-LICENSE.txt", "API.md", "logo.png", "examples/wave-clock.lua"):
        archive.write(path, root + path)

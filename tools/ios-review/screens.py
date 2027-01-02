"""Export only XCUITest attachments from successful checks, with no resizing."""
import json
from pathlib import Path
from shutil import copyfile
import struct
import sys

root = Path(sys.argv[1])
folder = root / "attachments"
manifest = json.loads((folder / "manifest.json").read_text())
out = root / "screens"
out.mkdir()
for label in ("01-home", "02-traffic", "03-findings", "04-scan", "05-assistant", "06-cases", "07-protect", "08-next-steps"):
    candidates = [a for test in manifest for a in test.get("attachments", [])
                  if a.get("suggestedHumanReadableName", "").startswith(label)]
    if len(candidates) != 1:
        raise SystemExit(f"Missing or duplicate {label}")
    src = folder / candidates[0]["exportedFileName"]
    if src.resolve().parent != folder.resolve():
        raise SystemExit("Unexpected attachment path")
    with src.open("rb") as f:
        header = f.read(24)
    if header[:8] != b"\x89PNG\r\n\x1a\n" or struct.unpack(">II", header[16:24]) != (1320, 2868):
        raise SystemExit(f"Check the iPhone display size or format for {label}")
    copyfile(src, out / (label + ".png"))
    print(f"{label} verified, 1320 x 2868")

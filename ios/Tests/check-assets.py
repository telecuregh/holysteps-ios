"""Offline checks for the caller datasets, privacy manifest and bundled extensions."""
from pathlib import Path
from datetime import date, timedelta
from xml.etree import ElementTree
from urllib.parse import urlsplit
import hashlib
import json
import plistlib
import re
import struct

ROOT = Path(__file__).resolve().parents[2]
IOS = ROOT / "ios"
APP = IOS / "Vigil"
EXT = IOS / "Extensions"


def require(condition, message):
    if not condition:
        raise ValueError(message)


def check_reports():
    buf = (APP / "fcc-voice.bin").read_bytes()
    magic, day, size = struct.unpack_from(">4sII", buf)
    require(magic == b"SLV1" and 1000 < size <= 220000 and len(buf) == 12 + 22 * size, "Invalid FCC index")
    dates = (EXT / "reported.txt").read_text(encoding="ascii").splitlines()
    snapshot = date.fromisoformat(dates[0])
    require(abs((snapshot - (date(1970, 1, 1) + timedelta(days=day))).days) <= 7, "Refresh both FCC files together")
    rows = {}
    previous = b""
    for pos in range(12, len(buf), 22):
        key, recorded, automatic, abandoned, live, last = struct.unpack_from(">12s5H", buf, pos)
        require(previous < key, "Out-of-order or duplicate lookup key")
        require(0 < day - last <= 365, "Complaint date out of range")
        rows[key] = (recorded + automatic + abandoned + live, last)
        previous = key
    labels = dates[1:]
    require(labels and labels == sorted(set(labels)), "CallKit entries must be unique and sorted")
    for digits in labels:
        require(re.fullmatch(r"1[2-9]\d{2}[2-9]\d{6}", digits) and digits[4:7] != "555", "Invalid US label")
        key = hashlib.sha256(("+" + digits).encode("ascii")).digest()[:12]
        count, latest = rows.get(key, (0, 0))
        require(count >= 5 and day - latest <= 91, "Label lacks recent, repeated complaints")
    print(f"FCC directory verified ({size} lookups, {len(labels)} repeated-complaint labels)")


def check_resources():
    manifest = plistlib.loads((APP / "PrivacyInfo.xcprivacy").read_bytes())
    require(not manifest["NSPrivacyTracking"] and not manifest["NSPrivacyCollectedDataTypes"], "Review Apple privacy answers")
    reasons = manifest["NSPrivacyAccessedAPITypes"]
    require(any(a["NSPrivacyAccessedAPIType"] == "NSPrivacyAccessedAPICategoryUserDefaults" and
                "CA92.1" in a["NSPrivacyAccessedAPITypeReasons"] for a in reasons), "Missing preferences declaration")
    for name, kind, cls in [("Calls", "com.apple.callkit.call-directory", "CallDirectory"),
                            ("Messages", "com.apple.identitylookup.message-filter", "MessageFilter")]:
        entry = plistlib.loads((EXT / (name + ".plist")).read_bytes())["NSExtension"]
        require(entry["NSExtensionPointIdentifier"] == kind and
                entry["NSExtensionPrincipalClass"] == "$(PRODUCT_MODULE_NAME)." + cls, "Wrong extension settings")
        require("class " + cls + ":" in (EXT / (name + ".swift")).read_text(), "Missing extension class")
    brokers = json.loads((APP / "brokers-2026.json").read_text())
    require(len(brokers) == len(set(b["id"] for b in brokers)), "Duplicate broker ID")
    require(all(isinstance(b["name"], str) and isinstance(b["notice"], str) and isinstance(b["hosts"], list)
                for b in brokers), "Invalid broker data")
    listed = [urlsplit(b["notice"]) for b in brokers if b["notice"]]
    require(all(url.scheme == "https" and url.hostname and not url.username and not url.password for url in listed),
            "Invalid broker link")
    print(f"{len(listed)} HTTPS notice URLs, {len(brokers)-len(listed)} names without listed notices")
    project = (IOS / "Vigil.xcodeproj/project.pbxproj").read_text()
    require(project.count("fileRef = A00000000000000000000313;") == 2, "Dated labels missing from app or extension")
    for suffix in ("", ".Messages", ".Calls"):
        setting = 'PRODUCT_BUNDLE_IDENTIFIER = "$(SHIELDLARK_BUNDLE_ID)' + suffix + '";'
        require(project.count(setting) == 2, "Verify both configurations for " + (suffix or "the host"))
    require('PRODUCT_BUNDLE_IDENTIFIER=' not in (IOS / "archive.sh").read_text(),
            "A global identifier override would replace both extension identifiers")
    for path in [*APP.glob("*.swift"), *EXT.glob("*.swift"), EXT / "reported.txt", APP / "brokers-2026.json", APP / "fcc-voice.bin"]:
        require(path.name in project, "Missing resource " + path.name)
    scheme = ElementTree.parse(IOS / "Vigil.xcodeproj/xcshareddata/xcschemes/Vigil.xcscheme")
    references = set(re.findall(r"\b[A-F0-9]{24}\b", project))
    definitions = re.findall(r"(?m)^\s*([A-F0-9]{24}) = \{", project)
    require(len(definitions) == len(references) and set(definitions) == references, "Broken Xcode project references")
    targets = {ref.get("BlueprintName"): ref.get("BlueprintIdentifier")
               for ref in scheme.findall(".//TestableReference[@skipped='NO']/BuildableReference")}
    test_id = targets.get("VigilNativeChecks")
    require(test_id and f"{test_id} = {{ isa = PBXNativeTarget;" in project and
            "path = Tests/NativeChecks.swift;" in project and (IOS / "Tests/NativeChecks.swift").is_file(),
            "The shared scheme must execute the iPhone UI tests")
    entries = scheme.findall(".//BuildActionEntry[@buildForTesting='YES'][@buildForArchiving='NO']/BuildableReference")
    require(any(ref.get("BlueprintIdentifier") == test_id for ref in entries), "UI tests must be excluded from archives")
    print(f"Extension metadata, scheme, privacy and {len(brokers)} broker records checked")


if __name__ == "__main__":
    check_reports()
    check_resources()

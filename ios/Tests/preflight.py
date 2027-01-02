"""Offline checks, plus an unsigned native build on a Mac with Xcode installed.

Run python3 ios/Tests/preflight.py from any directory. --native requires Xcode.
The portable branch evaluates the Swift rule constants against plain English
fixtures. Only the native branch executes the complete Swift classifiers.
"""
from pathlib import Path
from tempfile import TemporaryDirectory
import argparse
import json
import plistlib
import re
import shutil
import subprocess
import sys

HERE = Path(__file__).resolve().parent
IOS = HERE.parent
ROOT = IOS.parent
APP = IOS / "Vigil"


def require(condition, failure):
    if not condition:
        raise ValueError(failure)


def messages():
    source = (APP / "Inspection.swift").read_text(encoding="utf-8")
    checks = (APP / "Checks.swift").read_text(encoding="utf-8")
    patterns = {name: re.compile(expr) for name, expr in
                re.findall(r'static let (caution|negated|direct) = #"(.*?)"#', source)}
    require(len(patterns) == 3, "Review the request rules")
    # Only the literal sensitive + deception branch is reproducible outside Apple platforms.
    # No model, URL detection or hidden Unicode behavior is estimated here.
    literals = {}
    for conditional, title in re.findall(r'if ((?:activeRequest && )?has\(\[.*?\]\)) \{\s*flag\("([^"]+)"', source):
        literals[title] = [json.loads(words) for words in re.findall(r'has\((\[.*?\])\)', conditional)]
    sensitive, deception = [set(json.loads(items)) for items in
                            re.findall(r'!titles.isDisjoint\(with: (\[.*?\])\)', checks)]
    require(sensitive <= literals.keys() and "Secrecy" in literals, "Missing SMS rules")
    fixtures = json.loads((HERE / "messages.json").read_text(encoding="utf-8"))
    require(fixtures and {row["junk"] for row in fixtures} == {True, False}, "Incomplete message fixtures")
    for index, row in enumerate(fixtures):
        text = row["text"].lower()
        instructions = patterns["negated"].sub("", patterns["caution"].sub("", text))
        active = bool(patterns["direct"].search(instructions))
        titles = {title for title, clauses in literals.items()
                  if all(any(word in text for word in words) for words in clauses)}
        junk = bool(active and sensitive & titles and deception & titles)
        require(active == row["request"], f"Request mismatch at fixture {index}")
        require(junk == row["junk"], f"Junk mismatch at fixture {index}")
    print(f"Portable request and literal filtering checks passed on {len(fixtures)} messages", flush=True)


def payments():
    source = (APP / "Inspection.swift").read_text(encoding="utf-8")
    cues = {name: re.compile(expr) for name, expr in
            re.findall(r'static let payment(Context|Credit|Return|Approval|Negation) = #"(.*?)"#', source)}
    require(len(cues) == 5, "Review mobile payment patterns")
    rows = json.loads((HERE / "payments.json").read_text(encoding="utf-8"))
    require({row["review"] for row in rows} == {True, False}, "Incomplete payment fixtures")
    for index, row in enumerate(rows):
        text = cues["Negation"].sub(" ", row["text"].lower())
        review = cues["Context"].search(text) and (cues["Approval"].search(text) or
                 (cues["Credit"].search(text) and cues["Return"].search(text)))
        require(bool(review) == row["review"], f"Payment cue mismatch at fixture {index}")
    print(f"Portable wallet and receipt patterns passed on {len(rows)} messages", flush=True)


def notices():
    source = (APP / "Inspection.swift").read_text(encoding="utf-8")
    rules = {name: re.compile(pattern) for name, pattern in
             re.findall(r'static let notice(\w+) = #"(.*?)"#', source)}
    require(set(rules) == {"Choice", "Instructions", "Prefix", "Suffix", "Practice", "Control", "Terms"},
            "Review notice patterns")
    rows = json.loads((HERE / "notices.json").read_text(encoding="utf-8"))
    require({row["kind"] for row in rows} == {"defaultSale", "sale", "choice", "terms", "none"},
            "Incomplete notice fixtures")

    def classify(phrase):
        line = re.sub('[“”"]', "", " ".join(phrase.lower().split()))
        if rules["Choice"].search(line):
            return "choice"
        statement = rules["Instructions"].sub("", line)
        practice = rules["Suffix"].sub("", rules["Prefix"].sub("", statement))
        sells = rules["Practice"].search(practice)
        if statement != practice and (sells or rules["Control"].search(practice)):
            return "defaultSale"
        if sells:
            return "sale"
        return "terms" if rules["Terms"].search(line) else "none"

    priority = ["none", "terms", "choice", "sale", "defaultSale"]
    for index, row in enumerate(rows):
        outcome = max((classify(p) for p in re.split(r"[.!\n]", row["text"]) if p.strip()), key=priority.index)
        require(outcome == row["kind"], f"Privacy notice mismatch at fixture {index}, got {outcome}")
    print(f"Portable privacy notice patterns passed on {len(rows)} excerpts", flush=True)


def bundle(app):
    host = plistlib.loads((app / "Info.plist").read_bytes())
    executable = app / host["CFBundleExecutable"]
    require(executable.is_file() and executable.stat().st_size > 0, "Host executable missing")
    for name in ("Calls", "Messages"):
        ext = app / "PlugIns" / (name + ".appex")
        metadata = plistlib.loads((ext / "Info.plist").read_bytes())
        require(metadata["CFBundleIdentifier"] == host["CFBundleIdentifier"] + "." + name, f"Incorrect {name} identifier")
        require(host["CFBundleVersion"] == metadata["CFBundleVersion"], f"{name} version mismatch")
        binary = ext / metadata["CFBundleExecutable"]
        require(binary.is_file() and binary.stat().st_size > 0, f"{name} executable missing")
    labels = (IOS / "Extensions/reported.txt").read_bytes()
    require((app / "reported.txt").read_bytes() == (app / "PlugIns/Calls.appex/reported.txt").read_bytes() == labels,
            "The app and extension must use the same caller labels")
    for asset in ("fcc-voice.bin", "brokers-2026.json"):
        require((app / asset).read_bytes() == (APP / asset).read_bytes(),
                "Packaged data differs from the checked input for " + asset)
    # Xcode may change the serialization of property lists.
    privacy = "PrivacyInfo.xcprivacy"
    require(plistlib.loads((app / privacy).read_bytes()) == plistlib.loads((APP / privacy).read_bytes()),
            "Packaged privacy manifest differs from source")
    print("Validated the app and both embedded extensions", flush=True)


def run(*command):
    subprocess.run(command, cwd=ROOT, check=True)


def native():
    with TemporaryDirectory(prefix="shieldlark-ios-") as path:
        out = Path(path)
        run("xcrun", "--sdk", "macosx", "swiftc", APP / "Inspection.swift", APP / "Checks.swift",
            HERE / "main.swift", "-o", out / "rules")
        run(out / "rules")
        run("xcodebuild", "-quiet", "-project", IOS / "Vigil.xcodeproj", "-scheme", "Vigil",
            "-configuration", "Debug", "-destination", "generic/platform=iOS",
            "-disableAutomaticPackageResolution", "-skipPackageUpdates", "-derivedDataPath", out / "build",
            "CODE_SIGNING_ALLOWED=NO", "CODE_SIGNING_REQUIRED=NO", "build")
        bundle(out / "build/Build/Products/Debug-iphoneos/Vigil.app")


def main():
    args = argparse.ArgumentParser(description=__doc__)
    mode = args.add_mutually_exclusive_group()
    mode.add_argument("--native", action="store_true", help="fail if the native toolchain is unavailable")
    mode.add_argument("--portable", action="store_true", help="run the offline Python checks alone")
    mode.add_argument("--bundle", type=Path, help="inspect an existing local .app in place of building")
    options = args.parse_args()
    run(sys.executable, HERE / "check-assets.py")
    messages()
    payments()
    notices()
    if options.bundle:
        bundle(options.bundle)
    elif not options.portable and sys.platform == "darwin" and shutil.which("xcrun") and shutil.which("xcodebuild"):
        native()
    elif options.native:
        args.error("The native checks require macOS with Xcode")
    else:
        print("Swift execution and unsigned Xcode build skipped")


if __name__ == "__main__":
    main()

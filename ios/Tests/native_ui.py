"""Run the shared iPhone XCUITests on an installed runtime or an explicit QA phone."""
import argparse
import json
from pathlib import Path
import re
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory
from uuid import UUID, uuid4

IOS = Path(__file__).resolve().parents[1]


def parse_args(argv):
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--simulator", action="store_true", help="create and remove a fresh iPhone simulator")
    mode.add_argument("--device", metavar="UDID", help="install on a dedicated, paired test iPhone")
    parser.add_argument("--team", help="preconfigured local development team for the test phone")
    parser.add_argument("--bundle-id", help="separate provisioned identifier ending in .qa")
    parser.add_argument("--result", type=Path, help="new local .xcresult path to retain")
    args = parser.parse_args(argv)
    if args.device is not None:
        if not re.fullmatch(r"(?:[a-fA-F0-9]{8}-[a-fA-F0-9]{16}|[a-fA-F0-9]{40})", args.device):
            parser.error("Pass the hardware UDID of a paired test iPhone")
        if not re.fullmatch(r"[A-Z0-9]{10}", args.team or ""):
            parser.error("Physical tests require --team with a ten-character team ID")
        if not re.fullmatch(r"[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+\.qa", args.bundle_id or ""):
            parser.error("Physical tests require a separate --bundle-id ending in .qa")
    elif args.team is not None or args.bundle_id is not None:
        parser.error("Signing options apply only to --device")
    if args.result:
        args.result = args.result.absolute()
        if args.result.suffix != ".xcresult" or args.result.exists() or not args.result.parent.is_dir():
            parser.error("--result must be a new .xcresult path in an existing directory")
    return args


def choose_iphone(inventory):
    """Select a compatible device type, never an existing simulator's UDID."""
    choices = []
    for runtime in inventory["runtimes"]:
        identifier = runtime["identifier"]
        if not identifier.startswith("com.apple.CoreSimulator.SimRuntime.iOS-") or not runtime["isAvailable"]:
            continue
        version = tuple(map(int, runtime["version"].split(".")))
        if version < (17,):
            continue
        types = [device["identifier"] for device in runtime.get("supportedDeviceTypes", [])]
        types += [device.get("deviceTypeIdentifier", "") for device in inventory.get("devices", {}).get(identifier, [])
                  if device.get("isAvailable", True)]
        for kind in types:
            if kind.startswith("com.apple.CoreSimulator.SimDeviceType.iPhone-"):
                choices.append((version, kind.endswith("-Pro"), kind, identifier))
    if not choices:
        raise SystemExit("No compatible installed iPhone simulator runtime (iOS 17 or later)")
    return max(choices)[2:]


def verify_summary(summary):
    if (summary.get("result") != "Passed" or summary.get("passedTests", 0) < 4 or
            summary.get("failedTests") != 0 or summary.get("skippedTests") != 0 or
            summary.get("passedTests") != summary.get("totalTestCount")):
        raise SystemExit("XCUITest results were missing, skipped, incomplete or failed")
    print(f"{summary['passedTests']} native iPhone UI tests passed")


def run_ui(args):
    with TemporaryDirectory(prefix="shieldlark-ui-") as directory:
        out = Path(directory)
        result = args.result or out / "Native.xcresult"
        owned = None
        try:
            if args.simulator:
                sim = ["xcrun", "simctl"]
                inventory = json.loads(subprocess.check_output(sim + ["list", "-j"]))
                kind, runtime = choose_iphone(inventory)
                print("Creating temporary simulator", runtime, kind, flush=True)
                value = subprocess.check_output(sim + ["create", f"ShieldLark QA {uuid4()}", kind, runtime],
                                                text=True).strip()
                owned = str(UUID(value)).upper()
                subprocess.run(sim + ["bootstatus", owned, "-b"], check=True)
                destination = "platform=iOS Simulator,id=" + owned
                settings = ["SHIELDLARK_BUNDLE_ID=app.vigil.security.qa"]
            else:
                destination = "platform=iOS,id=" + args.device
                settings = ["DEVELOPMENT_TEAM=" + args.team, "SHIELDLARK_BUNDLE_ID=" + args.bundle_id]
            subprocess.run(["xcodebuild", "-quiet", "-project", IOS / "Vigil.xcodeproj", "-scheme", "Vigil",
                            "-configuration", "Debug", "-destination", destination, "-parallel-testing-enabled", "NO",
                            "-disableAutomaticPackageResolution", "-skipPackageUpdates", "-derivedDataPath", out / "build",
                            "-resultBundlePath", result, "-only-testing:VigilNativeChecks", *settings, "test"], check=True)
            summary = subprocess.check_output(["xcrun", "xcresulttool", "get", "test-results", "summary", "--path", result])
            verify_summary(json.loads(summary))
        finally:
            if owned:
                subprocess.run(sim + ["shutdown", owned], check=False)
                subprocess.run(sim + ["delete", owned], check=True)


if __name__ == "__main__":
    options = parse_args(sys.argv[1:])
    if sys.platform != "darwin" or not all(shutil.which(tool) for tool in ("xcrun", "xcodebuild")):
        raise SystemExit("Native iPhone UI tests require macOS with Xcode and an installed iOS SDK")
    run_ui(options)

"""Host-side checks for the runner. These do not run Xcode or exercise iOS."""
import contextlib
import io
import json
import subprocess
import unittest
from unittest.mock import patch

import native_ui


class RunnerChecks(unittest.TestCase):
    phone = "com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro"
    runtime = "com.apple.CoreSimulator.SimRuntime.iOS-26-1"
    fixture = {"runtimes": [{"identifier": runtime, "version": "26.1", "isAvailable": True}],
               "devices": {runtime: [{"deviceTypeIdentifier": phone, "udid": "existing"}]}}
    qa = ["--device", "00000000-0000000000000000", "--team", "ABCD123456", "--bundle-id", "example.test.qa"]

    def test_pick_type_without_reusing_a_phone(self):
        self.assertEqual(native_ui.choose_iphone(self.fixture), (self.phone, self.runtime))
        inventory = {"runtimes": [{"identifier": self.runtime, "version": "26.1", "isAvailable": True,
                                    "supportedDeviceTypes": [{"identifier": self.phone}]}]}
        self.assertEqual(native_ui.choose_iphone(inventory), (self.phone, self.runtime))
        for version, available in [("16.4", True), ("26.1", False)]:
            inventory["runtimes"][0].update(version=version, isAvailable=available)
            with self.assertRaises(SystemExit):
                native_ui.choose_iphone(inventory)

    def test_requires_explicit_qa_device_and_identifier(self):
        with contextlib.redirect_stderr(io.StringIO()):
            for argv in [[], ["--simulator", "--team", "ABCD123456"], self.qa[:-1] + ["app.vigil.security"],
                         ["--device", "any", *self.qa[2:]], self.qa[:2]]:
                with self.assertRaises(SystemExit):
                    native_ui.parse_args(argv)

    def test_incomplete_suite_cannot_pass(self):
        passed = dict(result="Passed", totalTestCount=4, passedTests=4, failedTests=0, skippedTests=0)
        for overrides in [dict(result="Failed"), dict(totalTestCount=0, passedTests=0),
                          dict(passedTests=3), dict(skippedTests=1), dict(failedTests=1)]:
            with self.assertRaises(SystemExit):
                native_ui.verify_summary({**passed, **overrides})

    @patch("native_ui.subprocess.run")
    @patch("native_ui.subprocess.check_output")
    def test_boot_failure_removes_only_temporary_phone(self, output, run):
        created = "ABCDEF01-1234-5678-ABCD-0123456789AB"
        output.side_effect = [json.dumps(self.fixture), created]
        run.side_effect = [subprocess.CalledProcessError(1, "bootstatus"), None, None]
        with contextlib.redirect_stdout(io.StringIO()), self.assertRaises(subprocess.CalledProcessError):
            native_ui.run_ui(native_ui.parse_args(["--simulator"]))
        self.assertEqual([call.args[0] for call in run.call_args_list], [
            ["xcrun", "simctl", "bootstatus", created, "-b"],
            ["xcrun", "simctl", "shutdown", created],
            ["xcrun", "simctl", "delete", created]])

    @patch("native_ui.subprocess.run")
    def test_device_uses_only_explicit_destination_and_existing_signing(self, run):
        run.side_effect = subprocess.CalledProcessError(1, "xcodebuild")
        with self.assertRaises(subprocess.CalledProcessError):
            native_ui.run_ui(native_ui.parse_args(self.qa))
        run.assert_called_once()
        command = run.call_args.args[0]
        self.assertIn("platform=iOS,id=" + self.qa[1], command)
        self.assertIn("SHIELDLARK_BUNDLE_ID=example.test.qa", command)
        self.assertNotIn("-allowProvisioningUpdates", command)
        self.assertNotIn("-allowProvisioningDeviceRegistration", command)

"""Exercise the archive checker with an isolated filesystem fixture, without Xcode."""
import contextlib
import io
import plistlib
import shutil
import tempfile
import unittest
from pathlib import Path

import preflight


class BundleChecks(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.app = Path(directory.name) / "Vigil.app"
        self.calls = self.app / "PlugIns/Calls.appex"
        self.messages = self.app / "PlugIns/Messages.appex"
        for directory, suffix in ((self.app, ""), (self.calls, ".Calls"), (self.messages, ".Messages")):
            directory.mkdir(parents=True)
            info = {"CFBundleIdentifier": "example.test" + suffix,
                    "CFBundleVersion": "100", "CFBundleExecutable": directory.stem}
            (directory / "Info.plist").write_bytes(plistlib.dumps(info))
            (directory / directory.stem).write_bytes(b"test")
        for folder in (self.app, self.calls):
            shutil.copyfile(preflight.IOS / "Extensions/reported.txt", folder / "reported.txt")
        for asset in ("fcc-voice.bin", "brokers-2026.json"):
            shutil.copyfile(preflight.APP / asset, self.app / asset)
        manifest = plistlib.loads((preflight.APP / "PrivacyInfo.xcprivacy").read_bytes())
        (self.app / "PrivacyInfo.xcprivacy").write_bytes(plistlib.dumps(manifest, fmt=plistlib.FMT_BINARY))

    def test_packaged_files_and_binary_manifest(self):
        with contextlib.redirect_stdout(io.StringIO()):
            preflight.bundle(self.app)

    def test_unrelated_extension_and_version_skew(self):
        metadata = self.messages / "Info.plist"
        base = plistlib.loads(metadata.read_bytes())
        for field, value in (("CFBundleIdentifier", "example.test.Calls"), ("CFBundleVersion", "9")):
            metadata.write_bytes(plistlib.dumps({**base, field: value}))
            with self.subTest(field=field), self.assertRaises(ValueError):
                preflight.bundle(self.app)

    def test_stale_packaged_assets_and_empty_executables(self):
        for path in (self.app / "fcc-voice.bin", self.app / "brokers-2026.json",
                     self.calls / "reported.txt", self.app / "PrivacyInfo.xcprivacy",
                     self.app / "Vigil", self.messages / "Messages"):
            with self.subTest(path=path.name):
                original = path.read_bytes()
                path.write_bytes(plistlib.dumps({}) if path.suffix == ".xcprivacy" else
                                 b"stale" if path.suffix else b"")
                with self.assertRaises(ValueError):
                    preflight.bundle(self.app)
                path.write_bytes(original)

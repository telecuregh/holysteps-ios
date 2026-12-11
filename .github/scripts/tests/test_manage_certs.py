#!/usr/bin/env python3
"""Offline guardrail tests for Apple development-certificate cleanup."""
import importlib.util
from pathlib import Path
import sys
import unittest


SCRIPTS = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(SCRIPTS))
SPEC = importlib.util.spec_from_file_location("manage_certs", SCRIPTS / "manage_certs.py")
certs = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(certs)


def certificate(cert_id, name, expiration, certificate_type="DEVELOPMENT"):
    return {
        "id": cert_id,
        "attributes": {
            "certificateType": certificate_type,
            "name": name,
            "expirationDate": expiration,
        },
    }


class CertificateGuardrailTests(unittest.TestCase):
    def test_selects_only_oldest_exact_ci_certificate(self):
        rows = [
            certificate("personal", "My MacBook", "2027-01-01"),
            certificate("new-ci", certs.CI_CERTIFICATE_NAME, "2027-12-07"),
            certificate("old-ci", certs.CI_CERTIFICATE_NAME, "2027-12-05"),
        ]
        self.assertEqual(certs.choose_oldest_ci_certificate(rows)["id"], "old-ci")

    def test_never_falls_back_to_personal_certificate(self):
        rows = [
            certificate("personal", "My MacBook", "2027-01-01"),
            certificate("distribution", certs.CI_CERTIFICATE_NAME, "2027-01-01", "DISTRIBUTION"),
        ]
        self.assertIsNone(certs.choose_oldest_ci_certificate(rows))


if __name__ == "__main__":
    unittest.main()

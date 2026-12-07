#!/usr/bin/env python3
"""Offline guardrail tests for subscription availability automation."""
import importlib.util
from pathlib import Path
import sys
import unittest


SCRIPTS = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(SCRIPTS))
SPEC = importlib.util.spec_from_file_location(
    "configure_subscription_availability", SCRIPTS / "configure_subscription_availability.py"
)
availability = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(availability)


class AvailabilityGuardrailTests(unittest.TestCase):
    def test_territories_are_normalized_and_deduplicated(self):
        self.assertEqual(availability.parse_territories(" usa, CAN,usa "), ["USA", "CAN"])

    def test_empty_territories_are_rejected(self):
        with self.assertRaises(ValueError):
            availability.parse_territories(" , ")

    def test_couple_is_hard_blocked(self):
        self.assertNotIn(availability.COUPLE_PRODUCT, availability.SELLABLE_PRODUCTS)

    def test_availability_payloads_are_deterministic(self):
        self.assertEqual(
            availability.territory_linkages({"USA", "CAN"}),
            [
                {"type": "territories", "id": "CAN"},
                {"type": "territories", "id": "USA"},
            ],
        )


if __name__ == "__main__":
    unittest.main()

#!/usr/bin/env python3
"""Offline safety tests for the App Store subscription pricing helper."""
from decimal import Decimal
import importlib.util
from pathlib import Path
import sys
import unittest
from unittest.mock import patch


SCRIPTS = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(SCRIPTS))
SPEC = importlib.util.spec_from_file_location("set_sub_prices", SCRIPTS / "set_sub_prices.py")
pricing = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(pricing)


class PricingSafetyTests(unittest.TestCase):
    def test_parse_prices_uses_exact_decimals(self):
        self.assertEqual(
            pricing.parse_prices("unified.calm.monthly=6.99, choose2.yearly=79.99"),
            {
                "unified.calm.monthly": Decimal("6.99"),
                "choose2.yearly": Decimal("79.99"),
            },
        )

    def test_parse_prices_rejects_bad_or_duplicate_entries(self):
        for raw in ("", "x", "x=nope", "x=0", "x=1,x=2"):
            with self.subTest(raw=raw), self.assertRaises(ValueError):
                pricing.parse_prices(raw)

    def test_all_pages_preserves_apple_pagination_query(self):
        responses = [
            {
                "data": [{"id": "one"}],
                "links": {
                    "next": "https://api.appstoreconnect.apple.com/v1/example?cursor=abc%3D%3D&limit=200"
                },
            },
            {"data": [{"id": "two"}]},
        ]
        with patch.object(pricing, "request", side_effect=responses) as request:
            self.assertEqual(
                pricing.all_pages("/example?limit=200", "token"),
                [{"id": "one"}, {"id": "two"}],
            )
        self.assertEqual(
            request.call_args_list[1].args[1], "/example?cursor=abc%3D%3D&limit=200"
        )

    def test_price_points_cover_only_available_territories(self):
        base = {
            "id": "usa-point",
            "attributes": {"customerPrice": "6.99"},
            "relationships": {"territory": {"data": {"id": "USA"}}},
        }
        canada = {
            "id": "can-point",
            "attributes": {"customerPrice": "8.99"},
            "relationships": {"territory": {"data": {"id": "CAN"}}},
        }
        with patch.object(pricing, "all_pages", side_effect=[[base], [canada]]):
            points = pricing.price_points_for(
                {"id": "subscription"}, Decimal("6.99"), {"USA", "CAN"}, "token"
            )
        self.assertEqual([point["id"] for point in points], ["can-point", "usa-point"])

    def test_price_points_abort_when_an_available_territory_is_missing(self):
        base = {
            "id": "usa-point",
            "attributes": {"customerPrice": "6.99"},
            "relationships": {"territory": {"data": {"id": "USA"}}},
        }
        with patch.object(pricing, "all_pages", side_effect=[[base], []]):
            with self.assertRaisesRegex(ValueError, "CAN"):
                pricing.price_points_for(
                    {"id": "subscription"}, Decimal("6.99"), {"USA", "CAN"}, "token"
                )


if __name__ == "__main__":
    unittest.main()

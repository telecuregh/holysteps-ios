#!/usr/bin/env python3
"""Offline checks (no App Store Connect calls) that the review allowlist is exactly what the app sells.
Run: python3 -m unittest discover -s .github/scripts -p 'test_*.py'"""
import base64
import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
os.environ.pop("CHOOSE_TWO_FOR_SALE", None)
import asc_catalog as ac  # noqa: E402
import submit_iaps  # noqa: E402
from configure_subscription_group import LEVELS, PUBLIC_NAMES  # noqa: E402

SWIFT = ac.read_swift()


class FakeCatalog(ac.Catalog):
    """A Catalog built from plain data instead of App Store Connect."""

    def __init__(self, groups):
        self.token, self.app_id = "t", "app"
        self.groups, self.subs, self.by_pid, self.group_of = {}, {}, {}, {}
        self.sub_versions, self.group_versions, self.app_versions = {}, {}, {}
        n = 0
        for gid, (name, products) in groups.items():
            self.groups[gid] = {"id": gid, "attributes": {"referenceName": name}}
            for pid, state in products.items():
                n += 1
                s = {"id": f"s{n}", "attributes": {"productId": pid, "state": state, "name": pid}}
                self.subs[s["id"]] = s
                self.by_pid[pid] = s
                self.group_of[pid] = self.groups[gid]


def legacy_and_live_catalog(state="READY_TO_SUBMIT"):
    legacy = {pid: "READY_TO_SUBMIT" for pid in ac.legacy_ids(SWIFT)}
    sold = {pid: state for pid in ac.for_sale_ids(SWIFT).values()}
    sold.update({pid: state for pid in ac.choose_two_ids(SWIFT)})
    return FakeCatalog({"g-complete": ("HolySteps Complete", sold), "g-legacy": ("Calm", legacy)})


class AllowlistTests(unittest.TestCase):
    def test_reads_the_twelve_for_sale_products_from_storekit(self):
        ids = set(ac.for_sale_ids(SWIFT).values())
        self.assertEqual(len(ids), 12)
        self.assertIn("com.holysteps.app.complete.monthly", ids)
        self.assertIn("com.holysteps.app.unified.family.yearly", ids)

    def test_for_sale_list_matches_the_canonical_catalog(self):
        # configure_subscription_group.LEVELS is the HolySteps Complete catalog (Choose 2 left out by default).
        self.assertEqual(set(ac.for_sale_ids(SWIFT).values()) | set(ac.choose_two_ids(SWIFT)), set(LEVELS))
        self.assertEqual(set(ac.choose_two_ids(SWIFT)),
                         {"com.holysteps.app.choose2.monthly", "com.holysteps.app.unified.choose2.yearly"})

    def test_allowlist_is_the_for_sale_list_with_couple_gated_by_its_flag(self):
        couple_on = ac.swift_flag("coupleForSale", SWIFT)
        sale = {**ac.for_sale_ids(SWIFT), **ac.choose_two_sale_ids(SWIFT)}
        expected = sorted(pid for item, pid in sale.items() if item != "couple_yearly" or couple_on)
        self.assertEqual(ac.submit_allowlist(SWIFT), expected)
        if not couple_on:
            self.assertNotIn("com.holysteps.app.unified.couple.yearly", ac.submit_allowlist(SWIFT))

    def test_choose_two_is_submitted_while_the_app_sells_it_and_never_legacy(self):
        allow = set(ac.submit_allowlist(SWIFT))
        self.assertEqual(len(ac.legacy_ids(SWIFT)), 11)
        self.assertFalse(allow & ac.legacy_ids(SWIFT))
        self.assertTrue(ac.swift_flag("chooseTwoForSale", SWIFT))
        self.assertTrue(ac.choose_two_ids(SWIFT) <= allow)
        off = SWIFT.replace("static let chooseTwoForSale = true", "static let chooseTwoForSale = false")
        self.assertFalse(set(ac.submit_allowlist(off)) & ac.choose_two_ids(off))
        self.assertTrue(all(p.startswith(ac.SOLD_PREFIXES + (ac.CHOOSE_TWO_PREFIX,)) for p in allow))

    def test_choose_two_has_names_and_review_text(self):
        for pid in ac.choose_two_ids(SWIFT):
            self.assertIn("Choose 2", ac.review_note(pid))
            name, desc = ac.en_us_name(pid)
            self.assertLessEqual(len(name), 30); self.assertLessEqual(len(desc), 55)
        self.assertNotIn("trial", " ".join(" ".join(PUBLIC_NAMES[p]["en-US"]) for p in ac.choose_two_ids(SWIFT)).lower())

    def test_couple_joins_when_the_app_sells_it(self):
        text = SWIFT.replace("static let coupleForSale = false", "static let coupleForSale = true")
        self.assertIn("com.holysteps.app.unified.couple.yearly", ac.submit_allowlist(text))

    def test_refuses_a_legacy_id_in_the_for_sale_list(self):
        text = SWIFT.replace('"com.holysteps.app.unified.fitness.monthly"', '"com.holysteps.app.fitness.monthly"', 1)
        with self.assertRaises(SystemExit):
            ac.submit_allowlist(text)

    def test_refuses_choose_two_in_the_for_sale_list_when_it_is_switched_off(self):
        text = SWIFT.replace('"com.holysteps.app.unified.cycle.yearly"', '"com.holysteps.app.unified.choose2.yearly"', 1)
        text = text.replace("static let chooseTwoForSale = true", "static let chooseTwoForSale = false")
        with self.assertRaises(SystemExit):
            ac.submit_allowlist(text)

    def test_every_allowlisted_product_has_english_review_text(self):
        for pid in ac.for_sale_ids(SWIFT).values():
            note = ac.review_note(pid)
            self.assertIn("WHERE:", note)
            self.assertIn("Subscribe", note)
            self.assertLess(len(note), 4000)
            name, desc = ac.en_us_name(pid)
            self.assertLessEqual(len(name), 30)
            self.assertLessEqual(len(desc), 55)
        self.assertEqual(ac.en_us_name("com.holysteps.app.unified.calm.monthly"),
                         PUBLIC_NAMES["com.holysteps.app.unified.calm.monthly"]["en-US"])


class SubmitPlanTests(unittest.TestCase):
    def test_plan_submits_only_the_allowlist_and_its_group(self):
        cat = legacy_and_live_catalog()
        allow = ac.submit_allowlist(SWIFT)
        group, to_submit, already, problems, skipped = submit_iaps.plan(cat, allow)
        self.assertEqual(group["id"], "g-complete")
        self.assertEqual(sorted(to_submit), allow)
        self.assertFalse(set(skipped) & set(allow))
        self.assertTrue(ac.legacy_ids(SWIFT) <= set(skipped))
        self.assertTrue(ac.choose_two_ids(SWIFT) <= set(to_submit))

    def test_missing_metadata_is_a_problem_not_a_submission(self):
        cat = legacy_and_live_catalog("MISSING_METADATA")
        _, to_submit, _, problems, _ = submit_iaps.plan(cat, ac.submit_allowlist(SWIFT))
        self.assertEqual(to_submit, [])
        self.assertEqual(len(problems), len(ac.submit_allowlist(SWIFT)))

    def test_split_groups_are_refused(self):
        cat = legacy_and_live_catalog()
        cat.group_of["com.holysteps.app.complete.yearly"] = cat.groups["g-legacy"]
        with self.assertRaises(SystemExit):
            cat.target_group(ac.submit_allowlist(SWIFT))


class ItemNamingTests(unittest.TestCase):
    def test_items_are_named_by_product_group_and_version(self):
        cat = legacy_and_live_catalog()
        cat.app_versions = {"v1": {"id": "v1", "attributes": {"versionString": "1.4.90", "appStoreState": "X"}}}
        legacy_pid = "com.holysteps.app.calm.monthly"
        sid = cat.by_pid[legacy_pid]["id"]
        enc = lambda raw: base64.urlsafe_b64encode(raw.encode()).decode().rstrip("=")  # noqa: E731
        sub = ac.describe_item({"id": enc(f"rs1|18|{sid}"), "attributes": {"state": "READY_FOR_REVIEW"}}, cat)
        self.assertEqual((sub["kind"], sub["product_id"]), ("subscription", legacy_pid))
        allow = ac.submit_allowlist(SWIFT)
        self.assertFalse(ac.item_allowed(sub, allow, "g-complete"))
        grp = ac.describe_item({"id": enc("rs1|17|g-legacy")}, cat)
        self.assertEqual((grp["kind"], grp["name"]), ("subscription group", "Calm"))
        self.assertFalse(ac.item_allowed(grp, allow, "g-complete"))
        ver = ac.describe_item({"id": "x", "relationships": {"appStoreVersion": {"data": {"id": "v1"}}}}, cat)
        self.assertEqual(ver["kind"], "app version")
        self.assertTrue(ac.item_allowed(ver, allow, "g-complete"))
        sold = ac.describe_item({"id": enc(f"rs1|18|{cat.by_pid[allow[0]]['id']}")}, cat)
        self.assertTrue(ac.item_allowed(sold, allow, "g-complete"))


if __name__ == "__main__":
    unittest.main()

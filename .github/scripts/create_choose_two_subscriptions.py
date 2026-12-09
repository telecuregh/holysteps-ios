#!/usr/bin/env python3
"""Create the canonical HolySteps subscriptions in the existing HolySteps Complete group.

The Complete monthly and yearly products are immutable anchors for the target group. The original split-group
products remain untouched for existing subscribers. Set APPLY=yes to create only missing canonical products; the
default is a read-only audit.
"""
import os
import sys

sys.path.insert(0, os.path.dirname(__file__))
from configure_subscription_group import CHOOSE_TWO_FOR_SALE, CHOOSE_TWO_IDS, LEVELS
from submit_review import api, make_jwt


PRODUCTS = {
    "com.holysteps.app.unified.family.yearly": {
        "name": "HolySteps Family Yearly",
        "subscriptionPeriod": "ONE_YEAR",
        "groupLevel": 1,
        "familySharable": True,
    },
    "com.holysteps.app.unified.couple.yearly": {
        "name": "HolySteps Couple Yearly",
        "subscriptionPeriod": "ONE_YEAR",
        "groupLevel": 2,
    },
    "com.holysteps.app.choose2.monthly": {
        "name": "Choose 2 Monthly",
        "subscriptionPeriod": "ONE_MONTH",
        "groupLevel": 4,
    },
    "com.holysteps.app.choose2.yearly": {
        "name": "Choose 2 Yearly",
        "subscriptionPeriod": "ONE_YEAR",
        "groupLevel": 4,
    },
    "com.holysteps.app.unified.calm.monthly": {
        "name": "HolySteps Faith Calm Monthly",
        "subscriptionPeriod": "ONE_MONTH",
        "groupLevel": 5,
    },
    "com.holysteps.app.unified.calm.yearly": {
        "name": "HolySteps Faith Calm Yearly",
        "subscriptionPeriod": "ONE_YEAR",
        "groupLevel": 5,
    },
    "com.holysteps.app.unified.fitness.monthly": {
        "name": "HolySteps Fitness Monthly",
        "subscriptionPeriod": "ONE_MONTH",
        "groupLevel": 5,
    },
    "com.holysteps.app.unified.fitness.yearly": {
        "name": "HolySteps Fitness Yearly",
        "subscriptionPeriod": "ONE_YEAR",
        "groupLevel": 5,
    },
    "com.holysteps.app.unified.cycle.monthly": {
        "name": "HolySteps Cycle Monthly",
        "subscriptionPeriod": "ONE_MONTH",
        "groupLevel": 5,
    },
    "com.holysteps.app.unified.cycle.yearly": {
        "name": "HolySteps Cycle Yearly",
        "subscriptionPeriod": "ONE_YEAR",
        "groupLevel": 5,
    },
    "com.holysteps.app.unified.wellness.monthly": {
        "name": "HolySteps Wellness Monthly",
        "subscriptionPeriod": "ONE_MONTH",
        "groupLevel": 5,
    },
    "com.holysteps.app.unified.wellness.yearly": {
        "name": "HolySteps Wellness Yearly",
        "subscriptionPeriod": "ONE_YEAR",
        "groupLevel": 5,
    },
}

# Choose 2 isn't an approved plan: never created unless the owner sets CHOOSE_TWO_FOR_SALE=yes.
if not CHOOSE_TWO_FOR_SALE:
    PRODUCTS = {pid: attrs for pid, attrs in PRODUCTS.items() if pid not in CHOOSE_TWO_IDS}

ANCHORS = {
    "com.holysteps.app.complete.monthly": "ONE_MONTH",
    "com.holysteps.app.complete.yearly": "ONE_YEAR",
}


def main():
    token = make_jwt(
        os.environ["ASC_KEY_ID"],
        os.environ["ASC_ISSUER_ID"],
        os.environ["ASC_KEY_P8"],
    )
    bundle = os.environ.get("APP_BUNDLE_ID", "com.holysteps.app")
    apply = os.environ.get("APPLY", "no").lower() in ("yes", "true", "1")

    apps = api("GET", f"/apps?filter[bundleId]={bundle}", token).get("data", [])
    if not apps:
        sys.exit(f"No app found for {bundle}")

    groups = api("GET", f"/apps/{apps[0]['id']}/subscriptionGroups?limit=50", token).get("data", [])
    subscriptions = {}
    membership = {}
    for group in groups:
        group_id = group["id"]
        group_name = group["attributes"].get("referenceName", "")
        items = api("GET", f"/subscriptionGroups/{group_id}/subscriptions?limit=200", token).get("data", [])
        for subscription in items:
            product_id = subscription["attributes"].get("productId")
            if product_id in LEVELS:
                subscriptions[product_id] = subscription
                membership[product_id] = (group_id, group_name)

    missing_anchors = sorted(set(ANCHORS) - set(subscriptions))
    if missing_anchors:
        sys.exit(
            "Refusing to create products because the Complete group anchors are missing: "
            + ", ".join(missing_anchors)
        )

    for product_id, expected_period in ANCHORS.items():
        actual_period = subscriptions[product_id]["attributes"].get("subscriptionPeriod")
        if actual_period != expected_period:
            sys.exit(f"{product_id} has period {actual_period}; expected {expected_period}")

    anchor_group_ids = {membership[product_id][0] for product_id in ANCHORS}
    if len(anchor_group_ids) != 1:
        lines = [
            f"  {product_id}: {membership[product_id][1]} ({membership[product_id][0]})"
            for product_id in sorted(ANCHORS)
        ]
        sys.exit("Refusing to create products because Complete anchors are in different groups:\n" + "\n".join(lines))

    group_id = next(iter(anchor_group_ids))
    group_name = membership["com.holysteps.app.complete.monthly"][1]
    print(f"Verified canonical target from Complete anchors: {group_name} ({group_id}); apply={apply}")

    for product_id, attributes in PRODUCTS.items():
        existing = subscriptions.get(product_id)
        if existing:
            existing_group_id, existing_group_name = membership[product_id]
            if existing_group_id != group_id:
                sys.exit(
                    f"{product_id} already exists in the wrong group: "
                    f"{existing_group_name} ({existing_group_id})"
                )
            period = existing["attributes"].get("subscriptionPeriod")
            if period != attributes["subscriptionPeriod"]:
                sys.exit(
                    f"{product_id} already exists with period {period}; "
                    f"expected {attributes['subscriptionPeriod']}"
                )
            if attributes.get("familySharable") and not existing["attributes"].get("familySharable"):
                sys.exit(f"{product_id} exists but Family Sharing is not enabled")
            print(f"  {product_id}: already exists in the correct group")
            continue

        print(
            f"  {product_id}: create {attributes['subscriptionPeriod']} at level "
            f"{attributes['groupLevel']}" + ("" if apply else " (audit only)")
        )
        if apply:
            api(
                "POST",
                "/subscriptions",
                token,
                {
                    "data": {
                        "type": "subscriptions",
                        "attributes": {"productId": product_id, **attributes},
                        "relationships": {
                            "group": {
                                "data": {"type": "subscriptionGroups", "id": group_id}
                            }
                        },
                    }
                },
            )

    if not apply:
        print("Audit passed. Re-run with APPLY=yes to create the missing products.")
        return

    refreshed = api("GET", f"/subscriptionGroups/{group_id}/subscriptions?limit=200", token).get("data", [])
    created_ids = {item["attributes"].get("productId") for item in refreshed}
    missing_after_create = sorted(set(LEVELS) - created_ids)
    if missing_after_create:
        sys.exit("Apple did not return the complete canonical catalog: " + ", ".join(missing_after_create))
    by_product_id = {item["attributes"].get("productId"): item for item in refreshed}
    not_shared = sorted(
        product_id for product_id, attributes in PRODUCTS.items()
        if attributes.get("familySharable") and not by_product_id[product_id]["attributes"].get("familySharable")
    )
    if not_shared:
        sys.exit("Family Sharing is not enabled for: " + ", ".join(not_shared))
    print("All canonical subscriptions exist in the verified HolySteps Complete group.")


if __name__ == "__main__":
    main()

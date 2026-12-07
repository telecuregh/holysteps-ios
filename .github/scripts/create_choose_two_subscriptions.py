#!/usr/bin/env python3
"""Create the two HolySteps Choose Two subscriptions in the existing HolySteps group.

The script is deliberately narrow and idempotent. It refuses to create anything unless every
pre-existing HolySteps subscription is present in exactly one group. Set APPLY=yes to create only
the missing Choose Two products; the default is a read-only audit.
"""
import os
import sys

sys.path.insert(0, os.path.dirname(__file__))
from configure_subscription_group import LEVELS
from submit_review import api, make_jwt


PRODUCTS = {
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

    anchors = set(LEVELS) - set(PRODUCTS)
    missing_anchors = sorted(anchors - set(subscriptions))
    if missing_anchors:
        sys.exit(
            "Refusing to create products because existing HolySteps subscriptions are missing: "
            + ", ".join(missing_anchors)
        )

    anchor_group_ids = {membership[product_id][0] for product_id in anchors}
    if len(anchor_group_ids) != 1:
        lines = [
            f"  {product_id}: {membership[product_id][1]} ({membership[product_id][0]})"
            for product_id in sorted(anchors)
        ]
        sys.exit("Refusing to create products because HolySteps subscriptions are split across groups:\n" + "\n".join(lines))

    group_id = next(iter(anchor_group_ids))
    group_name = next(name for gid, name in membership.values() if gid == group_id)
    print(f"Verified target group: {group_name} ({group_id}); apply={apply}")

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
    missing_after_create = sorted(set(PRODUCTS) - created_ids)
    if missing_after_create:
        sys.exit("Apple did not return the created products: " + ", ".join(missing_after_create))
    print("Choose Two subscriptions exist in the verified HolySteps subscription group.")


if __name__ == "__main__":
    main()

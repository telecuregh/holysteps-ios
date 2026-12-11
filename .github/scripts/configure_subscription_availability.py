#!/usr/bin/env python3
"""Audit or add UPFRONT availability for the canonical HolySteps subscriptions.

This is deliberately add-only: it never removes an existing territory, never enables
automatic future territories, and never touches Couple. APPLY=yes also requires the
exact confirmation phrase ENABLE UPFRONT AVAILABILITY.
"""
import os
import sys
from urllib.parse import quote, urlsplit

sys.path.insert(0, os.path.dirname(__file__))
from submit_review import api, make_jwt


BUNDLE_ID = "com.holysteps.app"
PLAN_TYPE = "UPFRONT"
CONFIRMATION = "ENABLE UPFRONT AVAILABILITY"
COUPLE_PRODUCT = "com.holysteps.app.unified.couple.yearly"
SELLABLE_PRODUCTS = (
    "com.holysteps.app.choose2.monthly",
    "com.holysteps.app.choose2.yearly",
    "com.holysteps.app.unified.calm.monthly",
    "com.holysteps.app.unified.calm.yearly",
    "com.holysteps.app.unified.fitness.monthly",
    "com.holysteps.app.unified.fitness.yearly",
    "com.holysteps.app.unified.cycle.monthly",
    "com.holysteps.app.unified.cycle.yearly",
    "com.holysteps.app.unified.wellness.monthly",
    "com.holysteps.app.unified.wellness.yearly",
    "com.holysteps.app.unified.family.yearly",
)


def all_pages(path, token):
    out = []
    while path:
        response = api("GET", path, token)
        out.extend(response.get("data", []))
        next_url = response.get("links", {}).get("next")
        if not next_url:
            break
        parsed = urlsplit(next_url)
        path = parsed.path.removeprefix("/v1")
        if parsed.query:
            path += "?" + parsed.query
    return out


def parse_territories(raw):
    territories = []
    for value in raw.split(","):
        territory = value.strip().upper()
        if territory and territory not in territories:
            territories.append(territory)
    if not territories:
        raise ValueError("at least one Apple territory ID is required")
    return territories


def subscriptions_for_app(app_id, token):
    result = {}
    for group in all_pages(f"/apps/{app_id}/subscriptionGroups?limit=50", token):
        for subscription in all_pages(
            f"/subscriptionGroups/{group['id']}/subscriptions?limit=200", token
        ):
            result[subscription.get("attributes", {}).get("productId")] = subscription
    return result


def upfront_plan(subscription_id, token):
    plans = all_pages(f"/subscriptions/{subscription_id}/planAvailabilities?limit=200", token)
    return next(
        (plan for plan in plans if plan.get("attributes", {}).get("planType") == PLAN_TYPE),
        None,
    )


def available_territories(plan, token):
    if not plan:
        return set()
    rows = all_pages(
        f"/subscriptionPlanAvailabilities/{quote(plan['id'], safe='')}/availableTerritories?limit=200",
        token,
    )
    return {row["id"] for row in rows}


def territory_linkages(territories):
    return [{"type": "territories", "id": territory} for territory in sorted(territories)]


def main():
    try:
        requested = set(parse_territories(os.environ.get("TERRITORIES", "USA")))
    except ValueError as error:
        sys.exit(str(error))
    apply = os.environ.get("APPLY", "no").strip().lower() in {"yes", "true", "1"}
    if apply and os.environ.get("CONFIRMATION", "") != CONFIRMATION:
        sys.exit(f"APPLY=yes requires confirmation: {CONFIRMATION}")

    token = make_jwt(
        os.environ["ASC_KEY_ID"], os.environ["ASC_ISSUER_ID"], os.environ["ASC_KEY_P8"]
    )
    apps = api("GET", f"/apps?filter[bundleId]={BUNDLE_ID}", token).get("data", [])
    if not apps:
        sys.exit(f"No app found for {BUNDLE_ID}")
    subscriptions = subscriptions_for_app(apps[0]["id"], token)
    missing_products = sorted(set(SELLABLE_PRODUCTS) - set(subscriptions))
    if missing_products:
        sys.exit("Missing canonical subscriptions: " + ", ".join(missing_products))

    valid_territories = {row["id"] for row in all_pages("/territories?limit=200", token)}
    unknown = sorted(requested - valid_territories)
    if unknown:
        sys.exit("Unknown Apple territory IDs: " + ", ".join(unknown))

    couple = subscriptions.get(COUPLE_PRODUCT)
    couple_plan = upfront_plan(couple["id"], token) if couple else None
    couple_territories = available_territories(couple_plan, token)
    print(
        f"BLOCKED {COUPLE_PRODUCT}: {len(couple_territories)} current territories; "
        "this workflow will not change Couple"
    )

    changes = []
    for product_id in SELLABLE_PRODUCTS:
        subscription = subscriptions[product_id]
        plan = upfront_plan(subscription["id"], token)
        current = available_territories(plan, token)
        additions = requested - current
        changes.append((product_id, subscription, plan, current, additions))
        action = "no change" if not additions else (
            f"create in {len(requested)} territories" if not plan else f"add {len(additions)} territories"
        )
        print(
            f"{'APPLY' if apply else 'AUDIT'} {product_id}: current={len(current)} "
            f"requested={len(requested)} -> {action}"
        )

    if not apply:
        print(
            "Audit only. No availability changed. Re-run with APPLY=yes and the exact confirmation "
            "only after sale availability is explicitly authorized."
        )
        return

    for product_id, subscription, plan, current, additions in changes:
        if not additions:
            continue
        target = current | requested
        if not plan:
            api(
                "POST",
                "/subscriptionPlanAvailabilities",
                token,
                {
                    "data": {
                        "type": "subscriptionPlanAvailabilities",
                        "attributes": {
                            "planType": PLAN_TYPE,
                            "availableInNewTerritories": False,
                        },
                        "relationships": {
                            "subscription": {
                                "data": {"type": "subscriptions", "id": subscription["id"]}
                            },
                            "availableTerritories": {"data": territory_linkages(target)},
                        },
                    }
                },
            )
        else:
            api(
                "PATCH",
                f"/subscriptionPlanAvailabilities/{quote(plan['id'], safe='')}/relationships/availableTerritories",
                token,
                {"data": territory_linkages(target)},
            )
        print(f"ENABLED {product_id}: added {', '.join(sorted(additions))}")
    print("UPFRONT availability update complete. Couple was not changed.")


if __name__ == "__main__":
    main()

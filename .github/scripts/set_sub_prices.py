#!/usr/bin/env python3
"""Set canonical subscription prices using Apple's current plan-type API.

The script intentionally does not create or change sale availability. Every requested
subscription must already have UPFRONT availability that includes USA. All products
are fully preflighted before the first price write, so a catalog error cannot leave a
half-configured batch.

Env: ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_P8,
     PRICES ("productIdSuffix=price,...", for example "fitness.monthly=8.99").
"""
from decimal import Decimal, InvalidOperation
import os
import sys
import time
from urllib.parse import quote, urlsplit
import urllib.error

sys.path.insert(0, os.path.dirname(__file__))
from submit_review import api, make_jwt


BUNDLE_ID = "com.holysteps.app"
PLAN_TYPE = "UPFRONT"


def request(method, path, token, body=None):
    """Retry only transient App Store Connect failures; never retry validation errors."""
    for attempt in range(5):
        try:
            return api(method, path, token, body)
        except urllib.error.HTTPError as error:
            if error.code not in {429, 500, 502, 503, 504} or attempt == 4:
                raise
            retry_after = error.headers.get("Retry-After") if error.headers else None
            delay = int(retry_after) if retry_after and retry_after.isdigit() else 2**attempt
            print(f"Transient Apple API error {error.code}; retrying in {delay}s", file=sys.stderr)
            time.sleep(delay)


def all_pages(path, token):
    out = []
    while path:
        response = request("GET", path, token)
        out.extend(response.get("data", []))
        next_url = response.get("links", {}).get("next")
        if not next_url:
            break
        parsed = urlsplit(next_url)
        path = parsed.path.removeprefix("/v1")
        if parsed.query:
            path += "?" + parsed.query
    return out


def parse_prices(raw):
    prices = {}
    for item in raw.split(","):
        item = item.strip()
        if not item:
            continue
        if "=" not in item:
            raise ValueError(f"Invalid price entry {item!r}; expected product=price")
        key, raw_price = (part.strip() for part in item.split("=", 1))
        if not key or key in prices:
            raise ValueError(f"Missing or duplicate product suffix: {key!r}")
        try:
            price = Decimal(raw_price)
        except InvalidOperation as error:
            raise ValueError(f"Invalid price for {key}: {raw_price!r}") from error
        if price <= 0:
            raise ValueError(f"Price for {key} must be greater than zero")
        prices[key] = price
    if not prices:
        raise ValueError("PRICES did not contain any product=price entries")
    return prices


def territory_id(price_point):
    return (
        price_point.get("relationships", {})
        .get("territory", {})
        .get("data", {})
        .get("id")
    )


def upfront_territories(subscription_id, token):
    plans = all_pages(f"/subscriptions/{subscription_id}/planAvailabilities?limit=200", token)
    upfront = next(
        (plan for plan in plans if plan.get("attributes", {}).get("planType") == PLAN_TYPE),
        None,
    )
    if not upfront:
        return None, set()
    territories = all_pages(
        f"/subscriptionPlanAvailabilities/{quote(upfront['id'], safe='')}/availableTerritories?limit=200",
        token,
    )
    return upfront, {territory["id"] for territory in territories}


def existing_price_point_ids(subscription_id, token):
    rows = all_pages(
        f"/subscriptions/{subscription_id}/prices?filter[planType]={PLAN_TYPE}"
        "&include=subscriptionPricePoint,territory&limit=200",
        token,
    )
    return {
        row.get("relationships", {}).get("subscriptionPricePoint", {}).get("data", {}).get("id")
        for row in rows
    } - {None}


def find_subscriptions(app_id, token):
    subscriptions = []
    for group in all_pages(f"/apps/{app_id}/subscriptionGroups?limit=50", token):
        subscriptions.extend(
            all_pages(f"/subscriptionGroups/{group['id']}/subscriptions?limit=200", token)
        )
    return subscriptions


def price_points_for(subscription, target, territories, token):
    subscription_id = subscription["id"]
    us_points = all_pages(
        f"/subscriptions/{subscription_id}/pricePoints?filter[territory]=USA"
        f"&filter[planType]={PLAN_TYPE}&include=territory&limit=8000",
        token,
    )
    base = next(
        (
            point
            for point in us_points
            if Decimal(str(point.get("attributes", {}).get("customerPrice"))) == target
        ),
        None,
    )
    if not base:
        raise ValueError(f"no USA {PLAN_TYPE} price point at {target}")

    base_id = quote(base["id"], safe="")
    equalized = all_pages(
        f"/subscriptionPricePoints/{base_id}/adjustedEqualizations"
        f"?filter[upfrontPricePointId]={base_id}&filter[planType]={PLAN_TYPE}"
        "&include=territory&limit=200",
        token,
    )
    by_territory = {territory_id(point): point for point in equalized if territory_id(point)}
    by_territory["USA"] = base
    missing = sorted(territories - set(by_territory))
    if missing:
        preview = ", ".join(missing[:12]) + ("…" if len(missing) > 12 else "")
        raise ValueError(f"no adjusted {PLAN_TYPE} price point for {preview}")
    return [by_territory[territory] for territory in sorted(territories)]


def main():
    try:
        wanted = parse_prices(os.environ["PRICES"])
    except (KeyError, ValueError) as error:
        sys.exit(f"Invalid PRICES: {error}")

    token = make_jwt(
        os.environ["ASC_KEY_ID"], os.environ["ASC_ISSUER_ID"], os.environ["ASC_KEY_P8"]
    )
    apps = request("GET", f"/apps?filter[bundleId]={BUNDLE_ID}", token).get("data", [])
    if not apps:
        sys.exit(f"No app found for {BUNDLE_ID}")

    by_suffix = {}
    for subscription in find_subscriptions(apps[0]["id"], token):
        product_id = subscription.get("attributes", {}).get("productId", "")
        prefix = BUNDLE_ID + "."
        suffix = product_id[len(prefix):] if product_id.startswith(prefix) else product_id
        by_suffix[suffix] = subscription

    missing_products = sorted(set(wanted) - set(by_suffix))
    if missing_products:
        sys.exit("Unknown subscription suffixes: " + ", ".join(missing_products))

    # Preflight every product before making the first irreversible price write.
    plans = []
    failures = []
    for suffix, target in wanted.items():
        subscription = by_suffix[suffix]
        plan, territories = upfront_territories(subscription["id"], token)
        if not plan:
            failures.append(f"{suffix}: no {PLAN_TYPE} plan availability")
            continue
        if "USA" not in territories:
            failures.append(f"{suffix}: {PLAN_TYPE} availability does not include USA")
            continue
        try:
            price_points = price_points_for(subscription, target, territories, token)
            existing = existing_price_point_ids(subscription["id"], token)
        except ValueError as error:
            failures.append(f"{suffix}: {error}")
            continue
        plans.append((suffix, target, subscription, territories, price_points, existing))
        pending = sum(point["id"] not in existing for point in price_points)
        print(
            f"PRECHECK {suffix}: USA {target}, {len(territories)} available territories, "
            f"{pending} price writes pending"
        )

    if failures:
        print("No prices were changed. Preflight failed:", file=sys.stderr)
        for failure in failures:
            print(f"  - {failure}", file=sys.stderr)
        sys.exit(
            "Configure and explicitly approve UPFRONT plan availability before setting prices."
        )

    failed = 0
    for suffix, target, subscription, territories, price_points, existing in plans:
        created = skipped = errors = 0
        for point in price_points:
            if point["id"] in existing:
                skipped += 1
                continue
            body = {
                "data": {
                    "type": "subscriptionPrices",
                    "attributes": {"startDate": None, "planType": PLAN_TYPE},
                    "relationships": {
                        "subscription": {
                            "data": {"type": "subscriptions", "id": subscription["id"]}
                        },
                        "subscriptionPricePoint": {
                            "data": {"type": "subscriptionPricePoints", "id": point["id"]}
                        },
                    },
                }
            }
            try:
                request("POST", "/subscriptionPrices", token, body)
                created += 1
            except Exception:
                errors += 1
        print(
            f"{suffix}: USA {target}; created {created}, already correct {skipped}, "
            f"errors {errors}, available territories {len(territories)}"
        )
        if errors:
            failed += 1
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()

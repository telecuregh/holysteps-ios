#!/usr/bin/env python3
"""Read-only audit of subscription plan availability and current US prices."""
import os
import sys
from urllib.parse import quote, urlsplit

sys.path.insert(0, os.path.dirname(__file__))
from submit_review import api, make_jwt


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


def availability(subscription_id, token):
    rows = []
    plans = all_pages(f"/subscriptions/{subscription_id}/planAvailabilities?limit=200", token)
    for plan in sorted(plans, key=lambda item: item.get("attributes", {}).get("planType", "")):
        territories = all_pages(
            f"/subscriptionPlanAvailabilities/{quote(plan['id'], safe='')}/availableTerritories?limit=200",
            token,
        )
        ids = {territory["id"] for territory in territories}
        attrs = plan.get("attributes", {})
        rows.append(
            f"{attrs.get('planType', '?')} territories={len(ids)} USA={'yes' if 'USA' in ids else 'no'} "
            f"new={'yes' if attrs.get('availableInNewTerritories') else 'no'}"
        )
    return rows


def us_prices(subscription_id, token):
    response = api(
        "GET",
        f"/subscriptions/{subscription_id}/prices?filter[territory]=USA"
        "&include=subscriptionPricePoint,territory&limit=200",
        token,
    )
    points = {
        item["id"]: item.get("attributes", {}).get("customerPrice")
        for item in response.get("included", [])
        if item.get("type") == "subscriptionPricePoints"
    }
    rows = []
    for price in response.get("data", []):
        attrs = price.get("attributes", {})
        point_id = (
            price.get("relationships", {})
            .get("subscriptionPricePoint", {})
            .get("data", {})
            .get("id")
        )
        rows.append(
            f"{attrs.get('planType', '?')} {points.get(point_id, '?')} from "
            f"{attrs.get('startDate') or 'start'}"
            + (" (keep existing)" if attrs.get("preserved") else "")
        )
    return rows


def main():
    token = make_jwt(
        os.environ["ASC_KEY_ID"], os.environ["ASC_ISSUER_ID"], os.environ["ASC_KEY_P8"]
    )
    apps = api("GET", "/apps?filter[bundleId]=com.holysteps.app", token).get("data", [])
    if not apps:
        sys.exit("No app found for com.holysteps.app")

    subscriptions = []
    for group in all_pages(f"/apps/{apps[0]['id']}/subscriptionGroups?limit=50", token):
        subscriptions.extend(
            all_pages(f"/subscriptionGroups/{group['id']}/subscriptions?limit=200", token)
        )
    for subscription in sorted(
        subscriptions, key=lambda item: item.get("attributes", {}).get("productId", "")
    ):
        attrs = subscription.get("attributes", {})
        plans = availability(subscription["id"], token)
        prices = us_prices(subscription["id"], token)
        print(
            f"{attrs.get('productId', '?')}  id={subscription['id']}  state={attrs.get('state', '?')}"
        )
        print("  availability: " + ("; ".join(plans) if plans else "none"))
        print("  USA prices:   " + ("; ".join(prices) if prices else "none"))


if __name__ == "__main__":
    main()

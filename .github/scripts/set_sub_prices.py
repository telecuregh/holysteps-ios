#!/usr/bin/env python3
"""Sets App Store subscription prices from a US price, with Apple's equalized price in every other territory.
Env: ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_P8, PRICES ("productIdSuffix=price,..." e.g. "fitness.monthly=3.00,choose2.monthly=6.00,choose2.yearly=39.99")."""
import os, sys
sys.path.insert(0, os.path.dirname(__file__))
from submit_review import make_jwt, api

# The owner's US prices (the same as StorePrices.defaults in Account.swift and Tests/Unit/StorePricesTests.swift).
# "calm" is the Faith plan's App Store name; the "unified." products carry the same prices as the originals.
OWNER_PRICES = {
    "calm.monthly": 3.00, "calm.yearly": 20.99,
    "fitness.monthly": 3.00, "fitness.yearly": 22.99,
    "cycle.monthly": 3.00, "cycle.yearly": 20.99,
    "wellness.monthly": 3.00, "wellness.yearly": 20.99,
    "choose2.monthly": 6.00, "choose2.yearly": 39.99,
    "complete.monthly": 10.00, "complete.yearly": 66.99,
    "couple.yearly": 99.99, "family.yearly": 119.99,
}

want = dict(x.strip().split("=") for x in os.environ["PRICES"].split(",") if x.strip())
# Checked before anything is sent to Apple: Choose 2 is priced like the others unless CHOOSE_TWO_FOR_SALE=no, and a price
# that differs from the owner's table needs ALLOW_PRICE_CHANGE=yes.
refused = []
for key, value in want.items():
    base = key[len("unified."):] if key.startswith("unified.") else key
    if base.startswith("choose2") and os.environ.get("CHOOSE_TWO_FOR_SALE", "yes").lower() not in ("yes", "true", "1"):
        refused.append(f"{key}: Choose 2 is switched off (CHOOSE_TWO_FOR_SALE=no); no price is set for it")
    elif base in OWNER_PRICES and abs(float(value) - OWNER_PRICES[base]) > 0.001 \
            and os.environ.get("ALLOW_PRICE_CHANGE", "no").lower() not in ("yes", "true", "1"):
        refused.append(f"{key}: {value} differs from the owner's price {OWNER_PRICES[base]}")
if refused:
    sys.exit("Refusing to set prices:\n  " + "\n  ".join(refused))

tok = make_jwt(os.environ["ASC_KEY_ID"], os.environ["ASC_ISSUER_ID"], os.environ["ASC_KEY_P8"])
app_id = api("GET", "/apps?filter[bundleId]=com.holysteps.app", tok)["data"][0]["id"]

def all_pages(path):
    out = []
    while path:
        r = api("GET", path, tok)
        out += r["data"]
        nxt = r.get("links", {}).get("next")
        path = nxt.replace("https://api.appstoreconnect.apple.com/v1", "") if nxt else None
    return out

subs = []
for g in api("GET", f"/apps/{app_id}/subscriptionGroups?limit=50", tok)["data"]:
    subs += api("GET", f"/subscriptionGroups/{g['id']}/subscriptions?limit=50", tok)["data"]
failed = 0
for s in subs:
    key = s["attributes"]["productId"].replace("com.holysteps.app.", "")
    if key not in want:
        continue
    target = float(want[key])
    us = all_pages(f"/subscriptions/{s['id']}/pricePoints?filter[territory]=USA&limit=200")
    pt = next((p for p in us if abs(float(p["attributes"]["customerPrice"]) - target) < 0.001), None)
    if not pt:
        print(f"{key}: no US price point at {target}"); failed += 1; continue
    eq = all_pages(f"/subscriptionPricePoints/{pt['id']}/equalizations?limit=200")
    ok = err = 0
    for p in [pt] + eq:
        body = {"data": {"type": "subscriptionPrices", "attributes": {"preserveCurrentPrice": False},
                "relationships": {"subscription": {"data": {"type": "subscriptions", "id": s["id"]}},
                                  "subscriptionPricePoint": {"data": {"type": "subscriptionPricePoints", "id": p["id"]}}}}}
        try:
            api("POST", "/subscriptionPrices", tok, body); ok += 1
        except Exception:
            err += 1
            if err > 3 and ok == 0:
                break
    print(f"{key}: US {target} set in {ok} territories, {err} errors")
    if err: failed += 1
    # Availability: every country or region, plus new ones as Apple adds them (like the earlier plans).
    try:
        has = api("GET", f"/subscriptions/{s['id']}/subscriptionAvailability", tok).get("data")
    except Exception:
        has = None
    if not has:
        terrs = [t["id"] for t in all_pages("/territories?limit=200")]
        try:
            api("POST", "/subscriptionAvailabilities", tok, {"data": {
                "type": "subscriptionAvailabilities", "attributes": {"availableInNewTerritories": True},
                "relationships": {"subscription": {"data": {"type": "subscriptions", "id": s["id"]}},
                                  "availableTerritories": {"data": [{"type": "territories", "id": t} for t in terrs]}}}})
            print(f"{key}: available in {len(terrs)} countries or regions")
        except Exception as e:
            print(f"{key}: could not set availability: {e}"); failed += 1
sys.exit(1 if failed else 0)

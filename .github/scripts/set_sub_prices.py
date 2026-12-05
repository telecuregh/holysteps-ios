#!/usr/bin/env python3
"""Sets App Store subscription prices from a US price, with Apple's equalized price in every other territory.
Env: ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_P8, PRICES ("productIdSuffix=price,..." e.g. "fitness.monthly=7.99")."""
import os, sys
sys.path.insert(0, os.path.dirname(__file__))
from submit_review import make_jwt, api

tok = make_jwt(os.environ["ASC_KEY_ID"], os.environ["ASC_ISSUER_ID"], os.environ["ASC_KEY_P8"])
want = dict(x.split("=") for x in os.environ["PRICES"].split(",") if x.strip())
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
sys.exit(1 if failed else 0)

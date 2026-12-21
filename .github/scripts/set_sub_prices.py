#!/usr/bin/env python3
"""Sets App Store subscription prices from a US price, with Apple's equalized price in every other territory.
Env: ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_P8, PRICES ("productIdSuffix=price,..." e.g. "fitness.monthly=3.00,choose2.monthly=6.00,choose2.yearly=39.99")."""
import os, sys
from concurrent.futures import ThreadPoolExecutor
sys.path.insert(0, os.path.dirname(__file__))
from submit_review import make_jwt, api as request
from urllib.error import HTTPError
import time, threading

gate = threading.Lock()
resume = 0.0
interval = 0.65

def api(method, path, *args):
    global resume, interval
    for attempt in range(12):
        with gate:
            time.sleep(max(0, resume - time.monotonic()))
            resume = time.monotonic() + interval
        try:
            return request(method, path, token(), *args)
        except HTTPError as exc:
            if exc.code != 429 or attempt == 11:
                raise
            retry = exc.headers.get("Retry-After", "")
            delay = max(int(retry) if retry.isdigit() else 0, min(300, 60 * (attempt + 1)))
            with gate:
                interval = min(1.5, interval + 0.15)
                resume = max(resume, time.monotonic() + delay)
            print(f"Rate limited. Waiting {delay}s. Quota {exc.headers.get('X-Rate-Limit')}", flush=True)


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
    if base not in OWNER_PRICES:
        refused.append(f"Unknown plan {key}")
    elif base.startswith("choose2") and os.environ.get("CHOOSE_TWO_FOR_SALE", "yes").lower() not in ("yes", "true", "1"):
        refused.append(f"{key}: Choose 2 is switched off (CHOOSE_TWO_FOR_SALE=no); no price is set for it")
    elif base in OWNER_PRICES and abs(float(value) - OWNER_PRICES[base]) > 0.001 \
            and os.environ.get("ALLOW_PRICE_CHANGE", "no").lower() not in ("yes", "true", "1"):
        refused.append(f"{key}: {value} differs from the owner's price {OWNER_PRICES[base]}")
if refused:
    sys.exit("Refusing to set prices:\n  " + "\n  ".join(refused))

def token():
    return make_jwt(os.environ["ASC_KEY_ID"], os.environ["ASC_ISSUER_ID"], os.environ["ASC_KEY_P8"])
app_id = api("GET", "/apps?filter[bundleId]=com.holysteps.app")["data"][0]["id"]

def all_pages(path):
    out = []
    while path:
        r = api("GET", path)
        out += r["data"]
        nxt = r.get("links", {}).get("next")
        path = nxt.replace("https://api.appstoreconnect.apple.com/v1", "") if nxt else None
    return out

subs = []
for g in api("GET", f"/apps/{app_id}/subscriptionGroups?limit=50")["data"]:
    subs += api("GET", f"/subscriptionGroups/{g['id']}/subscriptions?limit=50")["data"]
by_key = {s["attributes"]["productId"].removeprefix("com.holysteps.app."): s for s in subs}
missing = want.keys() - by_key.keys()
if not want or missing:
    sys.exit(f"Empty selection or missing products: {sorted(missing)}")

def update(key):
    sub = by_key[key]
    sid = sub["id"]
    target = float(want[key])
    us = all_pages(f"/subscriptions/{sid}/pricePoints?filter[territory]=USA&limit=200")
    pt = next((p for p in us if abs(float(p["attributes"]["customerPrice"]) - target) < 0.001), None)
    if not pt:
        nearest = sorted({float(p["attributes"]["customerPrice"]) for p in us}, key=lambda v: abs(v-target))[:2]
        print(f"{key}: no US price point at {target}, closest {nearest}", flush=True)
        return False
    eq = all_pages(f"/subscriptionPricePoints/{pt['id']}/equalizations?limit=200")
    path = f"/subscriptions/{sid}/prices?limit=200&include=subscriptionPricePoint"
    def current():
        rows = all_pages(path)
        if any(r["attributes"].get("startDate") for r in rows):
            raise ValueError(f"{key} has dated prices, check manually")
        return {r["relationships"]["subscriptionPricePoint"]["data"]["id"] for r in rows}

    before = current()
    points = {p["id"]: p for p in [pt] + eq}
    print(f"{key}: US {target:.2f}, {len(points)} territories, {len(before & points.keys())} already match", flush=True)
    # Never change product availability. Confirm US acceptance before applying Apple's equivalents.
    count = 0
    for pid in points:
        if pid in before:
            continue
        body = {"data": {"type": "subscriptionPrices", "attributes": {"preserveCurrentPrice": False},
                "relationships": {"subscription": {"data": {"type": "subscriptions", "id": sid}},
                                  "subscriptionPricePoint": {"data": {"type": "subscriptionPricePoints", "id": pid}}}}}
        api("POST", "/subscriptionPrices", body)
        count += 1
        if count % 50 == 0:
            print(f"{key}: applied {count} regional prices", flush=True)
    after = current()
    remaining = points.keys() - after
    print(f"{key}: US {target:.2f}, {len(remaining)} unverified of {len(points)}", flush=True)
    return not remaining

# Keep requests for each subscription sequential. Independent subscriptions can run together.
with ThreadPoolExecutor(max_workers=4) as pool:
    results = list(pool.map(update, want))
sys.exit(0 if all(results) else 1)

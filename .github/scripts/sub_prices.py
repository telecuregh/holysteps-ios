#!/usr/bin/env python3
"""Prints each subscription's current US price (and any scheduled change). Env: ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_P8."""
import os, sys
sys.path.insert(0, os.path.dirname(__file__))
from submit_review import make_jwt, api

tok = make_jwt(os.environ["ASC_KEY_ID"], os.environ["ASC_ISSUER_ID"], os.environ["ASC_KEY_P8"])
app_id = api("GET", "/apps?filter[bundleId]=com.holysteps.app", tok)["data"][0]["id"]
for g in api("GET", f"/apps/{app_id}/subscriptionGroups?limit=50", tok)["data"]:
    for s in api("GET", f"/subscriptionGroups/{g['id']}/subscriptions?limit=50", tok)["data"]:
        a = s["attributes"]
        r = api("GET", f"/subscriptions/{s['id']}/prices?filter[territory]=USA&include=subscriptionPricePoint&limit=50", tok)
        pts = {x["id"]: x["attributes"].get("customerPrice") for x in r.get("included", []) if x["type"] == "subscriptionPricePoints"}
        rows = []
        for p in r["data"]:
            pp = p["relationships"]["subscriptionPricePoint"]["data"]["id"]
            rows.append(f'{pts.get(pp)} from {p["attributes"].get("startDate") or "start"}{" (keep existing)" if p["attributes"].get("preserved") else ""}')
        print(f'{a["productId"]:<32} {s["id"]} {a.get("state")}: ' + "; ".join(rows))

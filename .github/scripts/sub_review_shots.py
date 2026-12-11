#!/usr/bin/env python3
"""Audit or add a product-specific review screenshot to approved subscriptions.

Default is read-only. Existing screenshots are never deleted or overwritten by automation. Upload mode requires a
fresh screenshot named for each product in .github/review/subscriptions; the old one-size-fits-all plans.png is never
used because it cannot truthfully show every product, price, and purchase path.
"""
import os, sys, hashlib, time, urllib.request
sys.path.insert(0, os.path.dirname(__file__))
from submit_review import make_jwt, api

from submit_iaps import APPROVED_PRODUCT_IDS

CONFIRMATION = "UPLOAD_APPROVED_HOLYSTEPS_REVIEW_SCREENSHOTS"

tok = make_jwt(os.environ["ASC_KEY_ID"], os.environ["ASC_ISSUER_ID"], os.environ["ASC_KEY_P8"])
upload = os.environ.get("ASC_SCREENSHOT_MODE") == "upload"
if upload and os.environ.get("ASC_CONFIRM") != CONFIRMATION:
    raise SystemExit(f"Refusing mutation: ASC_CONFIRM must equal {CONFIRMATION}")
print("mode:", "UPLOAD MISSING" if upload else "AUDIT ONLY")
app_id = api("GET", "/apps?filter[bundleId]=com.holysteps.app", tok)["data"][0]["id"]
subs = []
for g in api("GET", f"/apps/{app_id}/subscriptionGroups?limit=50", tok)["data"]:
    subs += api("GET", f"/subscriptionGroups/{g['id']}/subscriptions?limit=50", tok)["data"]
bad = 0
for s in subs:
    pid = s["attributes"]["productId"]
    if pid not in APPROVED_PRODUCT_IDS:
        print(f"{pid}: held/legacy product, skipped")
        continue
    try:
        cur = api("GET", f"/subscriptions/{s['id']}/appStoreReviewScreenshot", tok).get("data")
        if cur:
            print(f"{pid}: existing screenshot present — visually audit it in App Store Connect")
            continue
        if not upload:
            path = f".github/review/subscriptions/{pid}.png"
            print(f"{pid}: missing in App Store Connect; expected fresh file {path} (audit only)")
            continue
        path = f".github/review/subscriptions/{pid}.png"
        if not os.path.exists(path):
            raise RuntimeError(f"missing product-specific screenshot: {path}")
        data = open(path, "rb").read()
        if not data.startswith(b"\x89PNG\r\n\x1a\n"):
            raise RuntimeError(f"not a PNG: {path}")
        md5 = hashlib.md5(data).hexdigest()
        filename = os.path.basename(path)
        r = api("POST", "/subscriptionAppStoreReviewScreenshots", tok, {"data": {"type": "subscriptionAppStoreReviewScreenshots",
            "attributes": {"fileName": filename, "fileSize": len(data)},
            "relationships": {"subscription": {"data": {"type": "subscriptions", "id": s["id"]}}}}})["data"]
        for op in r["attributes"]["uploadOperations"]:
            chunk = data[op["offset"]:op["offset"] + op["length"]]
            req = urllib.request.Request(op["url"], data=chunk, method=op["method"])
            for h in op.get("requestHeaders", []):
                req.add_header(h["name"], h["value"])
            urllib.request.urlopen(req).read()
        api("PATCH", f"/subscriptionAppStoreReviewScreenshots/{r['id']}", tok, {"data": {"type": "subscriptionAppStoreReviewScreenshots",
            "id": r["id"], "attributes": {"uploaded": True, "sourceFileChecksum": md5}}})
        print(f"{pid}: screenshot uploaded")
    except Exception as e:
        bad += 1
        print(f"{pid}: FAILED {e}")
sys.exit(1 if bad else 0)

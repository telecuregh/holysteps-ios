#!/usr/bin/env python3
"""Audit or add a missing review screenshot to approved subscriptions.

Default is read-only. Existing screenshots are never deleted or overwritten by automation.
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
path = ".github/review/plans.png"
data = open(path, "rb").read()
md5 = hashlib.md5(data).hexdigest()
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
            print(f"{pid}: existing screenshot kept")
            continue
        if not upload:
            print(f"{pid}: missing screenshot (audit only)")
            continue
        r = api("POST", "/subscriptionAppStoreReviewScreenshots", tok, {"data": {"type": "subscriptionAppStoreReviewScreenshots",
            "attributes": {"fileName": "plans.png", "fileSize": len(data)},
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

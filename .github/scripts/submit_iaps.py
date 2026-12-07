"""Audit or submit only HolySteps' explicitly approved App Store subscription products.

Default is read-only. Mutation requires ASC_SUBMISSION_MODE=submit and the exact confirmation phrase. Subscription
groups are never submitted wholesale: that could include a legacy or held product such as Couple.
"""
import os, sys, json, urllib.error
sys.path.insert(0, os.path.dirname(__file__))
from submit_review import make_jwt, api

APPROVED_PRODUCT_IDS = {
    "com.holysteps.app.complete.monthly", "com.holysteps.app.complete.yearly",
    "com.holysteps.app.choose2.monthly", "com.holysteps.app.choose2.yearly",
    "com.holysteps.app.unified.calm.monthly", "com.holysteps.app.unified.calm.yearly",
    "com.holysteps.app.unified.fitness.monthly", "com.holysteps.app.unified.fitness.yearly",
    "com.holysteps.app.unified.cycle.monthly", "com.holysteps.app.unified.cycle.yearly",
    "com.holysteps.app.unified.wellness.monthly", "com.holysteps.app.unified.wellness.yearly",
    "com.holysteps.app.unified.family.yearly",
}
CONFIRMATION = "SUBMIT_APPROVED_HOLYSTEPS_PRODUCTS"

def main():
    token = make_jwt(os.environ["ASC_KEY_ID"], os.environ["ASC_ISSUER_ID"], os.environ["ASC_KEY_P8"])
    bundle = os.environ.get("APP_BUNDLE_ID", "com.holysteps.app")
    app_id = api("GET", f"/apps?filter[bundleId]={bundle}", token)["data"][0]["id"]
    submit = os.environ.get("ASC_SUBMISSION_MODE") == "submit"
    if submit and os.environ.get("ASC_CONFIRM") != CONFIRMATION:
        raise SystemExit(f"Refusing mutation: ASC_CONFIRM must equal {CONFIRMATION}")
    print("mode:", "SUBMIT" if submit else "AUDIT ONLY")
    groups = api("GET", f"/apps/{app_id}/subscriptionGroups?limit=50", token)["data"]
    failures = 0
    for g in groups:
        gname = g["attributes"].get("referenceName")
        print(f"group {gname}: inspected only (never submitted wholesale)")
        subs = api("GET", f"/subscriptionGroups/{g['id']}/subscriptions?limit=50", token)["data"]
        for s in subs:
            pid = s["attributes"].get("productId", "")
            name = s["attributes"].get("name") or pid
            state = s["attributes"].get("state")
            if pid not in APPROVED_PRODUCT_IDS:
                print(f"  sub {name} ({pid}): HELD/LEGACY, never submitted by automation; state {state}")
                continue
            if state not in ("READY_TO_SUBMIT",):
                print(f"  sub {name}: state {state}, skipped"); continue
            if not submit:
                print(f"  sub {name} ({pid}): READY_TO_SUBMIT candidate")
                continue
            try:
                api("POST", "/subscriptionSubmissions", token, {"data": {"type": "subscriptionSubmissions",
                    "relationships": {"subscription": {"data": {"type": "subscriptions", "id": s["id"]}}}}})
                print(f"  sub {name}: submitted")
            except urllib.error.HTTPError as e:
                failures += 1
                print(f"  sub {name}: {e.code} {getattr(e,'body','')[:300]}")
    if failures: raise SystemExit(1)

if __name__ == "__main__":
    main()

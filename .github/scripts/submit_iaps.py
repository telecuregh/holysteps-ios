"""Puts every subscription group and subscription that is ready (READY_TO_SUBMIT) into the app's review.
Uses the same App Store Connect API key as submit_review.py. Errors on one item never stop the others."""
import os, sys, json, urllib.error
sys.path.insert(0, os.path.dirname(__file__))
from submit_review import make_jwt, api

def main():
    token = make_jwt(os.environ["ASC_KEY_ID"], os.environ["ASC_ISSUER_ID"], os.environ["ASC_KEY_P8"])
    bundle = os.environ.get("APP_BUNDLE_ID", "com.holysteps.app")
    app_id = api("GET", f"/apps?filter[bundleId]={bundle}", token)["data"][0]["id"]
    groups = api("GET", f"/apps/{app_id}/subscriptionGroups?limit=50", token)["data"]
    for g in groups:
        gname = g["attributes"].get("referenceName")
        try:
            api("POST", "/subscriptionGroupSubmissions", token, {"data": {"type": "subscriptionGroupSubmissions",
                "relationships": {"subscriptionGroup": {"data": {"type": "subscriptionGroups", "id": g["id"]}}}}})
            print(f"group {gname}: submitted")
        except urllib.error.HTTPError as e:
            print(f"group {gname}: {e.code} {getattr(e,'body','')[:300]}")
        subs = api("GET", f"/subscriptionGroups/{g['id']}/subscriptions?limit=50", token)["data"]
        for s in subs:
            name = s["attributes"].get("name") or s["attributes"].get("productId")
            state = s["attributes"].get("state")
            if state not in ("READY_TO_SUBMIT",):
                print(f"  sub {name}: state {state}, skipped"); continue
            try:
                api("POST", "/subscriptionSubmissions", token, {"data": {"type": "subscriptionSubmissions",
                    "relationships": {"subscription": {"data": {"type": "subscriptions", "id": s["id"]}}}}})
                print(f"  sub {name}: submitted")
            except urllib.error.HTTPError as e:
                print(f"  sub {name}: {e.code} {getattr(e,'body','')[:300]}")

if __name__ == "__main__":
    main()

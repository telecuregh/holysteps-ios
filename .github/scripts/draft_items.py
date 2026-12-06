import os, sys, json
sys.path.insert(0, os.path.dirname(__file__))
from submit_review import make_jwt, api
tok = make_jwt(os.environ["ASC_KEY_ID"], os.environ["ASC_ISSUER_ID"], os.environ["ASC_KEY_P8"])
app_id = api("GET", "/apps?filter[bundleId]=com.holysteps.app", tok)["data"][0]["id"]
subs = api("GET", f"/reviewSubmissions?filter[app]={app_id}&filter[platform]=IOS&limit=20", tok)["data"]
for x in subs:
    print("submission", x["id"], x["attributes"].get("state"))
    try:
        it = api("GET", f"/reviewSubmissions/{x['id']}/items?limit=50", tok)
        for i in it["data"]:
            print("  item", i["id"], i["attributes"].get("state"), json.dumps({k: (v.get("data") or {}).get("type") for k, v in i.get("relationships", {}).items() if isinstance(v, dict) and v.get("data")}))
    except Exception as e:
        print("  items error", e)

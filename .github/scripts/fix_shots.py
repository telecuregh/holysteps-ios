"""Takes the subscriptions out of the draft submission so their review screenshots can be replaced, then runs the upload."""
import os, sys, subprocess
sys.path.insert(0, os.path.dirname(__file__))
from submit_review import make_jwt, api
tok = make_jwt(os.environ["ASC_KEY_ID"], os.environ["ASC_ISSUER_ID"], os.environ["ASC_KEY_P8"])
app_id = api("GET", "/apps?filter[bundleId]=com.holysteps.app", tok)["data"][0]["id"]
for x in api("GET", f"/reviewSubmissions?filter[app]={app_id}&filter[platform]=IOS&limit=20", tok)["data"]:
    if x["attributes"].get("state") != "READY_FOR_REVIEW":
        continue
    import base64
    for i in api("GET", f"/reviewSubmissions/{x['id']}/items?limit=50", tok)["data"]:
        raw = base64.urlsafe_b64decode(i["id"] + "=" * (-len(i["id"]) % 4)).decode()
        if raw.split("|")[1] == "18":
            api("DELETE", f"/reviewSubmissionItems/{i['id']}", tok)
            print("removed subscription item", raw.split("|")[2])
subprocess.run([sys.executable, os.path.join(os.path.dirname(__file__), "sub_review_shots.py")], check=True)

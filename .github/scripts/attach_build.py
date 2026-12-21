"""Attach a validated build to an existing draft without submitting or changing review items."""
import os
from submit_review import api, make_jwt

def main():
    env = os.environ
    version, build = env["ATTACH_VERSION"], env["BUILD_NUMBER"]
    if env["NO_SUBMIT"] != "yes" or env["REPLACE"] != "no" or not build.isdigit():
        raise SystemExit("Attach only requires no_submit=yes, replace=no and a numeric build.")
    jwt = make_jwt(env["ASC_KEY_ID"], env["ASC_ISSUER_ID"], env["ASC_KEY_P8"])
    def get(path):
        return api("GET", path, jwt)["data"]
    app, = get("/apps?filter[bundleId]=com.holysteps.app")
    app_id = app["id"]
    v, = [v for v in get(f"/apps/{app_id}/appStoreVersions?filter[platform]=IOS&limit=20")
          if v["attributes"]["versionString"] == version]
    if v["attributes"]["appStoreState"] not in {"READY_FOR_REVIEW", "PREPARE_FOR_SUBMISSION", "REJECTED", "METADATA_REJECTED", "DEVELOPER_REJECTED"}:
        raise SystemExit("Version is not editable")
    path = "/appStoreVersions/" + v["id"]
    detail = get(path + "/appStoreReviewDetail")["attributes"]
    print("Sign-in required:", bool(detail.get("demoAccountRequired")), "demo username present:", bool(detail.get("demoAccountName")), "password present:", bool(detail.get("demoAccountPassword")), flush=True)
    b, = get(f"/builds?filter[app]={app_id}&filter[version]={build}&filter[processingState]=VALID&limit=5")
    pre = get("/builds/" + b["id"] + "/preReleaseVersion")["attributes"]
    if pre["version"] != version or pre["platform"] != "IOS" or b["attributes"]["expired"]:
        raise SystemExit("Wrong version, platform or expired build")
    link = path + "/relationships/build"
    if (get(link) or {}).get("id") != b["id"]:
        api("PATCH", link, jwt, {"data": {"type": "builds", "id": b["id"]}})
    if get(link)["id"] != b["id"]:
        raise SystemExit("Build change not confirmed")
    print(f"Verified {version} ({build}). No submission or cancellation.")

if __name__ == "__main__":
    main()

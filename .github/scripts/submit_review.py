#!/usr/bin/env python3
"""
Submit HolySteps build to App Store review via App Store Connect API.
Requires env vars: ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_P8 (full text of .p8),
                   APP_BUNDLE_ID, BUILD_NUMBER
"""
import os, sys, time, json, math
import urllib.request, urllib.error

# ── JWT ─────────────────────────────────────────────────────────────────────
def _b64url(data: bytes) -> str:
    import base64
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode()

def make_jwt(key_id: str, issuer_id: str, key_pem: str) -> str:
    from cryptography.hazmat.primitives.serialization import load_pem_private_key
    from cryptography.hazmat.primitives.asymmetric.ec import ECDSA
    from cryptography.hazmat.primitives.hashes import SHA256
    header  = _b64url(json.dumps({"alg":"ES256","kid":key_id,"typ":"JWT"}).encode())
    payload = _b64url(json.dumps({
        "iss": issuer_id,
        "iat": int(time.time()),
        "exp": int(time.time()) + 1200,
        "aud": "appstoreconnect-v1",
    }).encode())
    msg = f"{header}.{payload}".encode()
    key = load_pem_private_key(key_pem.encode(), password=None)
    sig = key.sign(msg, ECDSA(SHA256()))
    from cryptography.hazmat.primitives.asymmetric.utils import decode_dss_signature
    r, s = decode_dss_signature(sig)
    raw = r.to_bytes(32,"big") + s.to_bytes(32,"big")
    return f"{header}.{payload}.{_b64url(raw)}"

BASE = "https://api.appstoreconnect.apple.com/v1"

def api(method: str, path: str, token: str, body=None):
    url  = BASE + path
    data = json.dumps(body).encode() if body else None
    req  = urllib.request.Request(url, data=data, method=method)
    req.add_header("Authorization", f"Bearer {token}")
    req.add_header("Content-Type", "application/json")
    try:
        with urllib.request.urlopen(req) as r:
            content = r.read()
            if not content:
                return {}   # 204 No Content or empty body
            return json.loads(content)
    except urllib.error.HTTPError as e:
        err_body = e.read().decode()
        print(f"HTTP {e.code} {method} {path}: {err_body}", file=sys.stderr)
        raise

def cancel_submission(ver_id: str, ver_string: str, token: str) -> bool:
    """Try multiple strategies to cancel an in-review submission. Returns True on success."""
    # Strategy 1: old appStoreVersionSubmissions relationship
    try:
        sub_info = api("GET", f"/appStoreVersions/{ver_id}/appStoreVersionSubmission", token)
        sub_id = (sub_info.get("data") or {}).get("id")
        if sub_id:
            print(f"  → Found submission id={sub_id} via old endpoint; deleting…")
            api("DELETE", f"/appStoreVersionSubmissions/{sub_id}", token)
            print(f"  → Cancelled submission for {ver_string}. Waiting 10s for state change…")
            time.sleep(10)
            return True
        else:
            print(f"  → Old submission endpoint returned no id (empty body or null data).")
    except Exception as e:
        print(f"  → Old submission endpoint failed: {e}")

    # Strategy 2: newer appStoreReviewSubmission (singular) relationship
    try:
        rsub_info = api("GET", f"/appStoreVersions/{ver_id}/appStoreReviewSubmission", token)
        rsub_id = (rsub_info.get("data") or {}).get("id")
        if rsub_id:
            print(f"  → Found review submission id={rsub_id} via new endpoint; deleting…")
            api("DELETE", f"/appStoreReviewSubmissions/{rsub_id}", token)
            print(f"  → Cancelled review submission for {ver_string}. Waiting 10s…")
            time.sleep(10)
            return True
        else:
            print(f"  → New review submission endpoint returned no id.")
    except Exception as e:
        print(f"  → New review submission endpoint failed: {e}")

    # Strategy 3: PATCH version state to DEVELOPER_REJECTED (last resort, may 422)
    try:
        print(f"  → Trying PATCH to reject version {ver_string} back to editable state…")
        api("PATCH", f"/appStoreVersions/{ver_id}", token, {
            "data": {
                "type": "appStoreVersions",
                "id": ver_id,
                "attributes": {"appStoreState": "DEVELOPER_REJECTED"}
            }
        })
        print(f"  → PATCH succeeded; waiting 10s…")
        time.sleep(10)
        return True
    except Exception as e:
        print(f"  → PATCH to reject version failed: {e}")

    return False

def main():
    key_id    = os.environ["ASC_KEY_ID"]
    issuer_id = os.environ["ASC_ISSUER_ID"]
    key_pem   = os.environ["ASC_KEY_P8"]
    bundle_id = os.environ.get("APP_BUNDLE_ID", "com.holysteps.app")
    build_num = os.environ.get("BUILD_NUMBER", "83")

    token = make_jwt(key_id, issuer_id, key_pem)

    # 1. Find the app
    apps = api("GET", f"/apps?filter[bundleId]={bundle_id}", token)
    if not apps["data"]:
        sys.exit(f"No app found for bundle ID {bundle_id}")
    app_id = apps["data"][0]["id"]
    print(f"App ID: {app_id}")

    # 2. Find the build by build number
    builds = api("GET", f"/builds?filter[app]={app_id}&filter[version]={build_num}&filter[processingState]=VALID&limit=5", token)
    if not builds["data"]:
        builds = api("GET", f"/builds?filter[app]={app_id}&filter[version]={build_num}&limit=5", token)
    if not builds["data"]:
        sys.exit(f"Build {build_num} not found (may still be processing — wait 10–20 min and retry)")
    build_id = builds["data"][0]["id"]
    build_state = builds["data"][0]["attributes"].get("processingState","?")
    print(f"Build ID: {build_id}  state: {build_state}")
    if build_state != "VALID":
        sys.exit(f"Build is still processing ({build_state}). Wait and retry.")

    # 3. Find or create an App Store version
    ver_id = None
    ver_string = f"1.4.{build_num}"
    editable_states = {"PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED"}
    blocking_states = {"WAITING_FOR_REVIEW", "IN_REVIEW", "PENDING_APPLE_RELEASE", "PENDING_DEVELOPER_RELEASE"}
    cancelled_ok = True  # track if we successfully cancelled a blocking version

    try:
        versions = api("GET",
            f"/apps/{app_id}/appStoreVersions?filter[platform]=IOS&limit=10",
            token)
        for v in versions.get("data", []):
            state = v["attributes"].get("appStoreState", "")
            vs = v["attributes"].get("versionString", "")
            print(f"  Found version {vs}  state={state}  id={v['id']}")
            if vs == ver_string and state in editable_states and ver_id is None:
                ver_id = v["id"]
                print(f"  → Using existing {ver_string} for submission")
            elif state in blocking_states:
                print(f"  → Version {vs} is {state}; attempting cancellation to unblock…")
                ok = cancel_submission(v["id"], vs, token)
                if not ok:
                    cancelled_ok = False
                    print(f"  ⚠️  Could not cancel {vs}. Will try creating {ver_string} anyway.")
    except Exception as e:
        print(f"Note: could not list existing versions ({e}); will try to create one")

    if not ver_id:
        print(f"Creating App Store version {ver_string}…")
        for attempt in range(3):
            try:
                resp = api("POST", "/appStoreVersions", token, {
                    "data": {
                        "type": "appStoreVersions",
                        "attributes": {
                            "platform": "IOS",
                            "versionString": ver_string,
                            "releaseType": "AFTER_APPROVAL",
                        },
                        "relationships": {
                            "app": {"data":{"type":"apps","id":app_id}}
                        }
                    }
                })
                ver_id = resp["data"]["id"]
                print(f"Created version {ver_string} (id={ver_id})")
                break
            except urllib.error.HTTPError as e:
                if e.code == 409 and attempt < 2:
                    print(f"  409 on attempt {attempt+1}; waiting 15s for state to settle…")
                    time.sleep(15)
                else:
                    sys.exit(
                        f"Could not find or create App Store version {ver_string}.\n"
                        "A version may still be in review — open App Store Connect → App Review\n"
                        "and manually remove it from review, then re-run this workflow."
                    )

    if not ver_id:
        sys.exit("No version ID available. Aborting.")

    # 4. Attach the build to the version
    print(f"Attaching build {build_id} to version {ver_id}…")
    api("PATCH", f"/appStoreVersions/{ver_id}/relationships/build", token, {
        "data": {"type":"builds","id":build_id}
    })

    # 5. Submit for review
    print("Submitting for App Store review…")
    resp = api("POST", "/appStoreVersionSubmissions", token, {
        "data": {
            "type": "appStoreVersionSubmissions",
            "relationships": {
                "appStoreVersion": {"data":{"type":"appStoreVersions","id":ver_id}}
            }
        }
    })
    sub_id = resp["data"]["id"]
    print(f"✅ Submitted! Submission ID: {sub_id}")
    print(f"   Version {ver_string} is now IN_REVIEW (or waiting in queue).")
    print(f"   Check App Store Connect → Apps → HolySteps → App Review")

if __name__ == "__main__":
    main()

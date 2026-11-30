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
    # DER → raw (r||s)
    from cryptography.hazmat.primitives.asymmetric.utils import decode_dss_signature
    r, s = decode_dss_signature(sig)
    raw = r.to_bytes(32,"big") + s.to_bytes(32,"big")
    return f"{header}.{payload}.{_b64url(raw)}"

# ── API helpers ──────────────────────────────────────────────────────────────
BASE = "https://api.appstoreconnect.apple.com/v1"

def api(method: str, path: str, token: str, body=None):
    url  = BASE + path
    data = json.dumps(body).encode() if body else None
    req  = urllib.request.Request(url, data=data, method=method)
    req.add_header("Authorization", f"Bearer {token}")
    req.add_header("Content-Type", "application/json")
    try:
        with urllib.request.urlopen(req) as r:
            return json.loads(r.read())
    except urllib.error.HTTPError as e:
        body = e.read().decode()
        print(f"HTTP {e.code} {method} {path}: {body}", file=sys.stderr)
        raise

# ── Main ─────────────────────────────────────────────────────────────────────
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
        # Also try without processingState filter in case it's still processing
        builds = api("GET", f"/builds?filter[app]={app_id}&filter[version]={build_num}&limit=5", token)
    if not builds["data"]:
        sys.exit(f"Build {build_num} not found (may still be processing — wait 10–20 min and retry)")
    build_id = builds["data"][0]["id"]
    build_state = builds["data"][0]["attributes"].get("processingState","?")
    print(f"Build ID: {build_id}  state: {build_state}")
    if build_state != "VALID":
        sys.exit(f"Build is still processing ({build_state}). Wait and retry.")

    # 3. Find or create an App Store version
    # GET_COLLECTION on /appStoreVersions is forbidden; use the app relationship endpoint.
    # Fetch ALL recent iOS versions (no state filter) so we find whichever one exists.
    ver_id = None
    ver_string = f"1.4.{build_num}"
    submittable_states = {
        "PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED",
        "METADATA_REJECTED", "WAITING_FOR_REVIEW"
    }
    try:
        versions = api("GET",
            f"/apps/{app_id}/appStoreVersions?filter[platform]=IOS&sort=-createdDate&limit=10",
            token)
        for v in versions.get("data", []):
            state = v["attributes"].get("appStoreState", "")
            vs = v["attributes"].get("versionString", "")
            print(f"  Found version {vs}  state={state}  id={v['id']}")
            if ver_id is None and state in submittable_states:
                ver_id = v["id"]
                ver_string = vs
                print(f"  → Using this version for submission")
    except Exception as e:
        print(f"Note: could not list existing versions ({e}); will try to create one")

    if not ver_id:
        # Create a new version
        print(f"Creating App Store version {ver_string}…")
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
        except Exception as e:
            sys.exit(f"Could not find or create an App Store version: {e}\n"
                     "Check App Store Connect — a live version may need to be removed first.")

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

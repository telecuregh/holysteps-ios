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

    # 3. Find or create an App Store version in PREPARE_FOR_SUBMISSION state
    # Use the app relationship path (GET_COLLECTION on /appStoreVersions is not allowed)
    ver_id = None
    ver_string = f"1.4.{build_num}"
    try:
        versions = api("GET",
            f"/apps/{app_id}/appStoreVersions?filter[appStoreState]=PREPARE_FOR_SUBMISSION&filter[platform]=IOS",
            token)
        if versions["data"]:
            ver_id = versions["data"][0]["id"]
            ver_string = versions["data"][0]["attributes"].get("versionString", ver_string)
            print(f"Existing version {ver_string} (id={ver_id}) — will attach build and submit")
    except Exception as e:
        print(f"Note: could not list existing versions ({e}); will create one")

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
            # Version may already exist — try to find it via GET_INSTANCE by guessing the latest
            # from the builds relationship
            print(f"Create failed ({e}). Trying to find version via build relationship…")
            build_info = api("GET", f"/builds/{build_id}?include=appStoreVersion", token)
            inc = build_info.get("included", [])
            asv = [x for x in inc if x.get("type") == "appStoreVersions"]
            if asv:
                ver_id = asv[0]["id"]
                ver_string = asv[0]["attributes"].get("versionString", ver_string)
                print(f"Found version via build: {ver_string} (id={ver_id})")
            else:
                sys.exit("Could not find or create an App Store version. Check App Store Connect manually.")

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

#!/usr/bin/env python3
"""
Submit HolySteps build to App Store review via App Store Connect API.
Requires env vars: ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_P8 (full text of .p8),
                   APP_BUNDLE_ID, BUILD_NUMBER
"""
import os, sys, time, json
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
            print(f"  → Found submission id={sub_id}; deleting…")
            api("DELETE", f"/appStoreVersionSubmissions/{sub_id}", token)
            print(f"  → Cancelled submission for {ver_string}. Waiting 10s for state change…")
            time.sleep(10)
            return True
        else:
            print(f"  → Old submission endpoint returned no id.")
    except Exception as e:
        print(f"  → Old submission endpoint failed: {e}")

    # Strategy 2: newer appStoreReviewSubmission relationship
    try:
        rsub_info = api("GET", f"/appStoreVersions/{ver_id}/appStoreReviewSubmission", token)
        rsub_id = (rsub_info.get("data") or {}).get("id")
        if rsub_id:
            print(f"  → Found review submission id={rsub_id}; deleting…")
            api("DELETE", f"/appStoreReviewSubmissions/{rsub_id}", token)
            print(f"  → Cancelled review submission. Waiting 10s…")
            time.sleep(10)
            return True
        else:
            print(f"  → New review submission endpoint returned no id.")
    except Exception as e:
        print(f"  → New review submission endpoint failed: {e}")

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

    # 2. Find the build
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

    # 3. Find or prepare an App Store version for submission
    ver_id = None          # exact match for ver_string
    fallback_id = None     # any editable version we can recycle
    ver_string = f"1.4.{build_num}"
    editable_states = {"PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED"}
    blocking_states = {"WAITING_FOR_REVIEW", "IN_REVIEW", "PENDING_APPLE_RELEASE", "PENDING_DEVELOPER_RELEASE"}

    try:
        versions = api("GET",
            f"/apps/{app_id}/appStoreVersions?filter[platform]=IOS&limit=10",
            token)
        for v in versions.get("data", []):
            state = v["attributes"].get("appStoreState", "")
            vs    = v["attributes"].get("versionString", "")
            print(f"  Found version {vs}  state={state}  id={v['id']}")

            if state in editable_states:
                if vs == ver_string and ver_id is None:
                    ver_id = v["id"]
                    print(f"  → Exact match: using existing {ver_string}")
                elif ver_id is None and fallback_id is None:
                    fallback_id = v["id"]
                    print(f"  → Editable fallback: will recycle version {vs} → {ver_string}")

            elif state in blocking_states:
                print(f"  → Version {vs} is {state}; attempting cancellation…")
                cancel_submission(v["id"], vs, token)
    except Exception as e:
        print(f"Note: could not list existing versions ({e}); will try to create one")

    # Use fallback editable version: update its versionString to match our target
    if ver_id is None and fallback_id is not None:
        ver_id = fallback_id
        print(f"Updating version string to {ver_string} on recycled version {ver_id}…")
        try:
            api("PATCH", f"/appStoreVersions/{ver_id}", token, {
                "data": {
                    "type": "appStoreVersions",
                    "id": ver_id,
                    "attributes": {
                        "versionString": ver_string,
                        "releaseType": "AFTER_APPROVAL",
                    }
                }
            })
            print(f"  → Version string updated to {ver_string}")
        except Exception as e:
            print(f"  → Warning: could not update version string: {e} (continuing anyway)")

    # Still no version? Try creating one fresh
    if ver_id is None:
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
        except urllib.error.HTTPError as e:
            sys.exit(
                f"Could not find or create App Store version {ver_string}.\n"
                "Open App Store Connect → App Review and manually remove any version\n"
                "in review or in a blocking state, then re-run this workflow."
            )

    if not ver_id:
        sys.exit("No version ID available. Aborting.")

    # 4. Attach the build to the version
    print(f"Attaching build {build_id} to version {ver_id}…")
    api("PATCH", f"/appStoreVersions/{ver_id}/relationships/build", token, {
        "data": {"type":"builds","id":build_id}
    })

    # 5. Submit for review via the reviewSubmissions API
    #    (POST /appStoreVersionSubmissions is retired: Apple now only allows DELETE on it)
    print("Submitting for App Store review…")
    sub_id = None
    reusable = {"READY_FOR_REVIEW", "UNRESOLVED_ISSUES"}
    try:
        subs = api("GET", f"/reviewSubmissions?filter[app]={app_id}&filter[platform]=IOS&limit=50", token)
        for s in subs.get("data", []):
            st = s["attributes"].get("state", "")
            print(f"  Review submission {s['id']}  state={st}")
            if st in reusable and sub_id is None:
                sub_id = s["id"]
            elif st in ("WAITING_FOR_REVIEW", "IN_REVIEW"):
                sys.exit(f"Submission {s['id']} is already {st}. Nothing to do; check App Store Connect.")
    except urllib.error.HTTPError:
        print("  Could not list review submissions; will create one")

    if sub_id is None:
        resp = api("POST", "/reviewSubmissions", token, {
            "data": {
                "type": "reviewSubmissions",
                "attributes": {"platform": "IOS"},
                "relationships": {"app": {"data": {"type": "apps", "id": app_id}}}
            }
        })
        sub_id = resp["data"]["id"]
        print(f"  Created review submission {sub_id}")
    else:
        print(f"  Reusing review submission {sub_id}")

    try:
        api("POST", "/reviewSubmissionItems", token, {
            "data": {
                "type": "reviewSubmissionItems",
                "relationships": {
                    "reviewSubmission": {"data": {"type": "reviewSubmissions", "id": sub_id}},
                    "appStoreVersion":  {"data": {"type": "appStoreVersions",  "id": ver_id}}
                }
            }
        })
        print(f"  Added version {ver_string} to the submission")
    except urllib.error.HTTPError as e:
        if e.code != 409:
            raise
        print("  Version already in the submission; continuing")

    api("PATCH", f"/reviewSubmissions/{sub_id}", token, {
        "data": {"type": "reviewSubmissions", "id": sub_id, "attributes": {"submitted": True}}
    })
    final = api("GET", f"/reviewSubmissions/{sub_id}", token)
    state = (final.get("data") or {}).get("attributes", {}).get("state", "?")
    print(f"✅ Submitted! Review submission {sub_id}  state={state}")
    print(f"   Version {ver_string} (build {build_num}) is waiting for App Review.")

if __name__ == "__main__":
    main()

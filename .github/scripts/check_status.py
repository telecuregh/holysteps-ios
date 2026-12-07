#!/usr/bin/env python3
"""
Read-only status check: print appStoreVersions and reviewSubmissions for the app,
with zero mutations. Used to see ground truth before touching submit_review.py further.
Requires env vars: ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_P8, APP_BUNDLE_ID
"""
import os, sys, time, json
import urllib.request, urllib.error

def _b64url(data: bytes) -> str:
    import base64
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode()

def make_jwt(key_id: str, issuer_id: str, key_pem: str) -> str:
    from cryptography.hazmat.primitives.serialization import load_pem_private_key
    from cryptography.hazmat.primitives.asymmetric.ec import ECDSA
    from cryptography.hazmat.primitives.hashes import SHA256
    header  = _b64url(json.dumps({"alg":"ES256","kid":key_id,"typ":"JWT"}).encode())
    payload = _b64url(json.dumps({
        "iss": issuer_id, "iat": int(time.time()), "exp": int(time.time()) + 1200,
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

def api(method, path, token):
    req = urllib.request.Request(BASE + path, method=method)
    req.add_header("Authorization", f"Bearer {token}")
    req.add_header("Content-Type", "application/json")
    try:
        with urllib.request.urlopen(req) as r:
            c = r.read()
            return json.loads(c) if c else {}
    except urllib.error.HTTPError as e:
        print(f"HTTP {e.code} {method} {path}: {e.read().decode()}", file=sys.stderr)
        raise

def main():
    token = make_jwt(os.environ["ASC_KEY_ID"], os.environ["ASC_ISSUER_ID"], os.environ["ASC_KEY_P8"])
    bundle_id = os.environ.get("APP_BUNDLE_ID", "com.holysteps.app")

    apps = api("GET", f"/apps?filter[bundleId]={bundle_id}", token)
    app_id = apps["data"][0]["id"]
    print(f"App ID: {app_id}")

    print("\n== appStoreVersions (platform=IOS) ==")
    versions = api("GET", f"/apps/{app_id}/appStoreVersions?filter[platform]=IOS&limit=10", token)
    for v in versions.get("data", []):
        a = v["attributes"]
        print(f"  id={v['id']}  versionString={a.get('versionString')}  appStoreState={a.get('appStoreState')}  releaseType={a.get('releaseType')}")
        rel = v.get("relationships", {})
        build_rel = rel.get("build", {}).get("data")
        print(f"    build relationship: {build_rel}")

    print("\n== reviewSubmissions (platform=IOS) ==")
    subs = api("GET", f"/reviewSubmissions?filter[app]={app_id}&filter[platform]=IOS&limit=50", token)
    for s in subs.get("data", []):
        a = s["attributes"]
        print(f"  id={s['id']}  state={a.get('state')}  platform={a.get('platform')}")

    print("\n== items on each non-COMPLETE submission ==")
    for s in subs.get("data", []):
        st = s["attributes"].get("state")
        if st == "COMPLETE":
            continue
        items = api("GET", f"/reviewSubmissions/{s['id']}/items", token)
        print(f"  Submission {s['id']} ({st}):")
        for it in items.get("data", []):
            print(f"    item id={it['id']}  raw={json.dumps(it)[:500]}")

    print("\n== subscriptions ==")
    groups = api("GET", f"/apps/{app_id}/subscriptionGroups?limit=50", token)
    for g in groups.get("data", []):
        print(f"  group {g['attributes'].get('referenceName')} id={g['id']}")
        subs2 = api("GET", f"/subscriptionGroups/{g['id']}/subscriptions?limit=50", token)
        for x in subs2.get("data", []):
            a = x["attributes"]
            locs = api("GET", f"/subscriptions/{x['id']}/subscriptionLocalizations?limit=50", token).get("data", [])
            try:
                shot = api("GET", f"/subscriptions/{x['id']}/appStoreReviewScreenshot", token).get("data")
            except Exception:
                shot = None
            print(f"    {a.get('productId')}  level={a.get('groupLevel')}  state={a.get('state')}  period={a.get('subscriptionPeriod')}  locales={[l['attributes'].get('locale')+':'+str(l['attributes'].get('state')) for l in locs]}  reviewShot={'yes' if shot else 'no'}  note={'yes' if a.get('reviewNote') else 'no'}")

if __name__ == "__main__":
    main()

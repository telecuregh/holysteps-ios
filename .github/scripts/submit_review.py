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
        e.body = err_body   # stash so callers can branch on Apple's own error text (e.fp is now drained)
        raise

def remove_from_review(app_id: str, token: str) -> bool:
    """Takes the submission that is waiting for (or in) App Review back out, so a newer build can replace it.
    Uses the reviewSubmissions API ("Remove from Review" in App Store Connect). Returns True if one was removed."""
    subs = api("GET", f"/reviewSubmissions?filter[app]={app_id}&filter[platform]=IOS&limit=50", token)
    active = [x for x in subs.get("data", []) if x["attributes"].get("state") in ("WAITING_FOR_REVIEW", "IN_REVIEW")]
    for x in active:
        print(f"  → Removing review submission {x['id']} ({x['attributes'].get('state')}) from App Review…")
        api("PATCH", f"/reviewSubmissions/{x['id']}", token, {
            "data": {"type": "reviewSubmissions", "id": x["id"], "attributes": {"canceled": True}}
        })
    # Wait until Apple has finished taking them out (CANCELING → done).
    for x in active:
        for _ in range(36):
            st = api("GET", f"/reviewSubmissions/{x['id']}", token)["data"]["attributes"].get("state", "")
            if st not in ("WAITING_FOR_REVIEW", "IN_REVIEW", "CANCELING"):
                print(f"  → Submission {x['id']} is now {st}")
                break
            time.sleep(10)
        else:
            sys.exit(f"Submission {x['id']} is still being removed from review. Re-run this workflow in a few minutes.")
    return bool(active)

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
    ver_string = os.environ.get("VERSION_STRING", "").strip() or ("1.4.412" if build_num == "443" else f"1.4.{build_num}")  # marketing version (1.4.412) differs from build number (443)
    # READY_FOR_REVIEW means the version is already staged inside a not-yet-submitted reviewSubmission
    # (build attached, validated) — not "editable" in Apple's sense, but for our matching purposes it's
    # a state we recognize as "this is our version" so step 3 doesn't try to create a duplicate.
    editable_states = {"PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED", "READY_FOR_REVIEW"}
    blocked = []           # versions waiting for review / in review (replaced only when REPLACE=yes)
    replace = os.environ.get("REPLACE", "no").strip().lower() in ("yes", "true", "1")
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
                blocked.append((v["id"], vs, state))
    except Exception as e:
        print(f"Note: could not list existing versions ({e}); will try to create one")

    # A version is already waiting for (or in) review: with REPLACE=yes, take it out and put this build in its place.
    if blocked and ver_id is None and fallback_id is None:
        if not replace:
            sys.exit("Version " + ", ".join(f"{vs} ({st})" for _, vs, st in blocked) +
                     " is already with App Review. Run again with replace = yes to swap in build " + build_num + ".")
        remove_from_review(app_id, token)
        bid, bvs, _ = blocked[0]
        for _ in range(36):   # the version becomes editable (DEVELOPER_REJECTED) once it's out of review
            st = api("GET", f"/appStoreVersions/{bid}", token)["data"]["attributes"].get("appStoreState", "")
            if st in editable_states:
                print(f"  → Version {bvs} is now {st}; reusing it for {ver_string}")
                if bvs == ver_string: ver_id = bid
                else: fallback_id = bid
                break
            time.sleep(10)
        else:
            sys.exit(f"Version {bvs} hasn't become editable yet. Re-run this workflow in a few minutes.")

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
    try:
        api("PATCH", f"/appStoreVersions/{ver_id}/relationships/build", token, {
            "data": {"type":"builds","id":build_id}
        })
    except urllib.error.HTTPError as e:
        # A version already sitting in READY_FOR_REVIEW (staged in a not-yet-submitted reviewSubmission)
        # may refuse a repeat PATCH of a relationship it already holds — harmless, carry on.
        if e.code != 409:
            raise
        print("  Build relationship PATCH got 409 (likely already attached); continuing")

    # 4b. What's New and App Review notes from .github/review/ (if present)
    here = os.path.dirname(os.path.abspath(__file__))
    def read_text(name):
        f = os.path.join(here, "..", "review", name)
        return open(f, encoding="utf-8").read().strip() if os.path.exists(f) else ""
    whats_new = read_text("whats_new.txt")
    if whats_new:
        locs = api("GET", f"/appStoreVersions/{ver_id}/appStoreVersionLocalizations?limit=50", token)
        for loc in locs.get("data", []):
            if loc["attributes"].get("locale", "").startswith("en"):
                try:
                    api("PATCH", f"/appStoreVersionLocalizations/{loc['id']}", token, {
                        "data": {"type": "appStoreVersionLocalizations", "id": loc["id"], "attributes": {"whatsNew": whats_new[:4000]}}})
                    print(f"  What's New set ({loc['attributes'].get('locale')})")
                except urllib.error.HTTPError as e:
                    print(f"  Could not set What's New for {loc['attributes'].get('locale')}: {e}")
    notes = read_text("notes.txt")
    # The reviewer's demo account and the contact details: copied from the newest earlier version that has them, so a
    # new version never goes to review without the test account (values are never printed).
    KEEP = ("demoAccountName", "demoAccountPassword", "demoAccountRequired", "contactFirstName", "contactLastName",
            "contactPhone", "contactEmail")
    carried = {}
    try:
        vers = api("GET", f"/apps/{app_id}/appStoreVersions?filter[platform]=IOS&limit=20", token).get("data", [])
        for v in vers:
            if v["id"] == ver_id:
                continue
            d = api("GET", f"/appStoreVersions/{v['id']}/appStoreReviewDetail", token).get("data") or {}
            a = d.get("attributes") or {}
            if a.get("demoAccountName") and a.get("demoAccountPassword"):
                carried = {k: a.get(k) for k in KEEP if a.get(k) is not None}
                break
    except urllib.error.HTTPError as e:
        print(f"  Could not read an earlier version's review details: {e}")
    attrs = dict(carried)
    if notes:
        attrs["notes"] = notes[:4000]
    if attrs:
        try:
            det = api("GET", f"/appStoreVersions/{ver_id}/appStoreReviewDetail", token).get("data")
            if det:
                have = det.get("attributes") or {}
                if have.get("demoAccountName") and have.get("demoAccountPassword"):
                    attrs = {k: v for k, v in attrs.items() if k not in KEEP}   # keep what this version already has
                if attrs:
                    api("PATCH", f"/appStoreReviewDetails/{det['id']}", token, {
                        "data": {"type": "appStoreReviewDetails", "id": det["id"], "attributes": attrs}})
            else:
                api("POST", "/appStoreReviewDetails", token, {
                    "data": {"type": "appStoreReviewDetails", "attributes": attrs,
                             "relationships": {"appStoreVersion": {"data": {"type": "appStoreVersions", "id": ver_id}}}}})
            print("  App Review notes set" + ("; demo account and contact copied from the earlier version" if carried else
                  "; WARNING: no demo account found on an earlier version"))
        except urllib.error.HTTPError as e:
            print(f"  Could not set App Review details: {e}")

    if os.environ.get("NO_SUBMIT", "").strip().lower() in ("yes", "true", "1"):
        print(f"NO_SUBMIT: version {ver_string} is ready with build {build_num}. Finish in App Store Connect (attach in-app purchases, then Add for Review).")
        return

    # 5. Submit for review via the reviewSubmissions API
    #    (POST /appStoreVersionSubmissions is retired: Apple now only allows DELETE on it)
    print("Submitting for App Store review…")
    sub_id = None
    reusable = {"READY_FOR_REVIEW"}
    # UNRESOLVED_ISSUES submissions are not reused: reusing one here was observed to 409 forever on the final
    # "submitted: true" PATCH ("Version is not ready to be submitted yet") even minutes after the version and
    # build were correctly attached — the submission itself seems to get stuck, not the version. Cancel it and
    # start a fresh submission instead.
    stuck = []
    try:
        subs = api("GET", f"/reviewSubmissions?filter[app]={app_id}&filter[platform]=IOS&limit=50", token)
        for s in subs.get("data", []):
            st = s["attributes"].get("state", "")
            print(f"  Review submission {s['id']}  state={st}")
            if st in reusable and sub_id is None:
                sub_id = s["id"]
            elif st == "UNRESOLVED_ISSUES":
                stuck.append(s["id"])
            elif st in ("WAITING_FOR_REVIEW", "IN_REVIEW"):
                sys.exit(f"Submission {s['id']} is already {st}. Nothing to do; check App Store Connect.")
    except urllib.error.HTTPError:
        print("  Could not list review submissions; will create one")

    for sid in stuck:
        # Canceling a reviewSubmission does NOT detach its reviewSubmissionItems: the appStoreVersion
        # stays "part of another submission" (a 409 on any later attempt to add it elsewhere) until the
        # item itself is removed. Remove the items first, then cancel the now-empty submission.
        print(f"  → Freeing submission {sid} (UNRESOLVED_ISSUES): removing its items before canceling…")
        try:
            items = api("GET", f"/reviewSubmissions/{sid}/items", token)
            for it in items.get("data", []):
                iid = it["id"]
                print(f"    Removing item {iid} (submission {sid})…")
                try:
                    api("DELETE", f"/reviewSubmissionItems/{iid}", token)
                except urllib.error.HTTPError as e:
                    print(f"    (couldn't remove item {iid}: {e}; continuing anyway)")
        except urllib.error.HTTPError as e:
            print(f"    (couldn't list items for {sid}: {e}; continuing anyway)")
        try:
            api("PATCH", f"/reviewSubmissions/{sid}", token, {
                "data": {"type": "reviewSubmissions", "id": sid, "attributes": {"canceled": True}}
            })
        except urllib.error.HTTPError as e:
            print(f"    (couldn't cancel {sid}: {e}; continuing anyway)")

    if stuck:
        print("  Waiting a few seconds for Apple's backend to release the freed version…")
        time.sleep(8)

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

    def add_item():
        api("POST", "/reviewSubmissionItems", token, {
            "data": {
                "type": "reviewSubmissionItems",
                "relationships": {
                    "reviewSubmission": {"data": {"type": "reviewSubmissions", "id": sub_id}},
                    "appStoreVersion":  {"data": {"type": "appStoreVersions",  "id": ver_id}}
                }
            }
        })

    try:
        add_item()
        print(f"  Added version {ver_string} to the submission")
    except urllib.error.HTTPError as e:
        if e.code != 409:
            raise
        body = getattr(e, "body", "") or ""
        if "already added to this reviewSubmission" in body:
            # Apple's own error confirms the item is already attached to *this* submission — nothing
            # more to do (this is the normal case when reusing an already-READY_FOR_REVIEW submission,
            # or when an earlier run's add eventually landed asynchronously after we'd stopped watching).
            print(f"  Version {ver_string} is already on submission {sub_id}; continuing")
        elif "already added to another reviewSubmission" in body:
            # It's still attached elsewhere (e.g. a just-freed submission hasn't fully released it yet
            # on Apple's backend) — wait a bit and retry once.
            print(f"  Version {ver_string} is still attached to a different submission — retrying once…")
            time.sleep(8)
            add_item()
            print(f"  Added version {ver_string} to the submission (retry)")
        else:
            print(f"  Unexpected 409 adding the item — retrying once…")
            time.sleep(8)
            add_item()
            print(f"  Added version {ver_string} to the submission (retry)")

    api("PATCH", f"/reviewSubmissions/{sub_id}", token, {
        "data": {"type": "reviewSubmissions", "id": sub_id, "attributes": {"submitted": True}}
    })
    final = api("GET", f"/reviewSubmissions/{sub_id}", token)
    state = (final.get("data") or {}).get("attributes", {}).get("state", "?")
    print(f"✅ Submitted! Review submission {sub_id}  state={state}")
    print(f"   Version {ver_string} (build {build_num}) is waiting for App Review.")

if __name__ == "__main__":
    main()

#!/usr/bin/env python3
"""App Review metadata for the subscriptions the app sells, and only those (asc_catalog.submit_allowlist, read from
StoreKitManager.forSaleProductIdsByItem). Legacy and Choose 2 products are never touched.
  * App Review screenshot: .github/review/plans.png (the real plans screen), uploaded when missing or failed (or, with
    REPLACE_SHOTS=yes, when a different image is there).
  * Review note: English, from asc_catalog.review_note (the style of .github/review/notes.txt).
  * en-US display name and description: created when missing; they go to App Review with the subscription.
It also reports what it can't fix itself (no US price, no availability, no en-US group name, no Spanish).
Products waiting for or in review are locked by Apple and skipped.
Env: ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_P8, DRY_RUN (yes = print only), REPLACE_SHOTS (yes = replace a different
image with plans.png), STRICT (yes = exit 1 unless every allowlisted product ends ready, in review or approved).
"""
import hashlib
import os
import sys
import time
import urllib.error
import urllib.request

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from asc_catalog import (Catalog, DONE, IN_FLIGHT, READY, REVIEW_SHOT, api, en_us_name, env_yes,  # noqa: E402
                         find_app_id, get_or_none, review_note, submit_allowlist, token_from_env)


def _shot_status(token, sub, md5):
    cur = get_or_none(f"/subscriptions/{sub['id']}/appStoreReviewScreenshot", token)
    if not cur:
        return None, "missing"
    a = cur.get("attributes") or {}
    if (a.get("assetDeliveryState") or {}).get("state") == "FAILED":
        return cur, "failed"
    if a.get("sourceFileChecksum") and a["sourceFileChecksum"] != md5:
        return cur, "a different image"
    return cur, "ok"


def _upload_shot(token, sub, cur, data, md5):
    if cur:
        api("DELETE", f"/subscriptionAppStoreReviewScreenshots/{cur['id']}", token)
    r = api("POST", "/subscriptionAppStoreReviewScreenshots", token, {"data": {
        "type": "subscriptionAppStoreReviewScreenshots",
        "attributes": {"fileName": os.path.basename(REVIEW_SHOT), "fileSize": len(data)},
        "relationships": {"subscription": {"data": {"type": "subscriptions", "id": sub["id"]}}}}})["data"]
    for op in r["attributes"]["uploadOperations"]:
        chunk = data[op["offset"]:op["offset"] + op["length"]]
        req = urllib.request.Request(op["url"], data=chunk, method=op["method"])
        for h in op.get("requestHeaders", []):
            req.add_header(h["name"], h["value"])
        urllib.request.urlopen(req).read()
    api("PATCH", f"/subscriptionAppStoreReviewScreenshots/{r['id']}", token, {"data": {
        "type": "subscriptionAppStoreReviewScreenshots", "id": r["id"],
        "attributes": {"uploaded": True, "sourceFileChecksum": md5}}})


def _audit(token, sid):
    """What App Store Connect needs that this script doesn't set: a US price and sale availability."""
    gaps = []
    try:
        if not api("GET", f"/subscriptions/{sid}/prices?filter[territory]=USA&limit=1", token).get("data"):
            gaps.append("no US price (run 'Set subscription prices' with the owner's price)")
    except urllib.error.HTTPError as e:
        gaps.append(f"US price unreadable (HTTP {e.code})")
    try:
        if not get_or_none(f"/subscriptions/{sid}/subscriptionAvailability", token):
            gaps.append("no availability (App Store Connect > Subscriptions > product > Availability)")
    except urllib.error.HTTPError as e:
        print(f"    (availability unreadable: HTTP {e.code})")
    return gaps


def run(token, cat, allowlist, dry_run, replace_shots=False):
    """Returns {product id: {'state', 'actions', 'gaps'}} for every allowlisted product."""
    data = open(REVIEW_SHOT, "rb").read()
    md5 = hashlib.md5(data).hexdigest()
    group = cat.target_group(allowlist)
    report = {}
    print(f"Review metadata for {len(allowlist)} products in {group['attributes'].get('referenceName')}"
          + (" (DRY RUN)" if dry_run else ""))
    try:
        glocs = api("GET", f"/subscriptionGroups/{group['id']}/subscriptionGroupLocalizations?limit=50", token)
        glocales = sorted(x["attributes"].get("locale") for x in glocs.get("data", []))
        print(f"  group localizations: {glocales or 'none'}" + ("" if "en-US" in glocales else "   <-- en-US group name missing"))
    except urllib.error.HTTPError as e:
        print(f"  group localizations unreadable (HTTP {e.code})")

    for pid in allowlist:
        sub = cat.by_pid[pid]
        sid, attrs = sub["id"], sub["attributes"]
        state = attrs.get("state")
        entry = report[pid] = {"state": state, "actions": [], "gaps": []}
        if state in IN_FLIGHT | DONE:
            print(f"  {pid}: {state}, metadata locked by Apple, skipped")
            continue
        acts = entry["actions"]
        # 1. App Review screenshot
        cur, shot = _shot_status(token, sub, md5)
        if shot in ("missing", "failed") or (replace_shots and shot != "ok"):
            acts.append(f"screenshot ({shot})")
            if not dry_run:
                try:
                    _upload_shot(token, sub, cur, data, md5)
                except Exception as e:  # keep going: the summary shows what's still missing
                    entry["gaps"].append(f"screenshot upload failed: {e}")
        # 2. English review note
        note = review_note(pid)
        if (attrs.get("reviewNote") or "").strip() != note:
            acts.append("review note")
            if not dry_run:
                try:
                    api("PATCH", f"/subscriptions/{sid}", token, {"data": {"type": "subscriptions", "id": sid,
                                                                             "attributes": {"reviewNote": note}}})
                except urllib.error.HTTPError as e:
                    entry["gaps"].append(f"review note failed: HTTP {e.code}")
        # 3. en-US localization (Spanish is reported, not written here)
        locs = api("GET", f"/subscriptions/{sid}/subscriptionLocalizations?limit=50", token).get("data", [])
        by_locale = {x["attributes"].get("locale"): x for x in locs}
        if "en-US" not in by_locale:
            name, desc = en_us_name(pid)
            acts.append(f"en-US name '{name}'")
            if not dry_run:
                try:
                    api("POST", "/subscriptionLocalizations", token, {"data": {"type": "subscriptionLocalizations",
                        "attributes": {"locale": "en-US", "name": name, "description": desc},
                        "relationships": {"subscription": {"data": {"type": "subscriptions", "id": sid}}}}})
                except urllib.error.HTTPError as e:
                    entry["gaps"].append(f"en-US localization failed: HTTP {e.code}")
        else:
            entry["en_state"] = by_locale["en-US"]["attributes"].get("state")
        entry["spanish"] = sorted(l for l in by_locale if l.startswith("es"))
        entry["gaps"] += _audit(token, sid)
        verb = "WOULD set" if dry_run else "set"
        print(f"  {pid} [{state}]: " + (f"{verb} " + ", ".join(acts) if acts else "nothing to change")
              + ("" if entry["spanish"] else "; no Spanish localization")
              + "".join(f"\n      GAP: {g}" for g in entry["gaps"]))

    if not dry_run and any(r["actions"] for r in report.values()):
        _wait_for_states(token, cat, allowlist, report)
    return report


def _wait_for_states(token, cat, allowlist, report, timeout=150):
    """Apple re-checks a product after its metadata changes; wait until none of the changed ones is MISSING_METADATA."""
    deadline = time.time() + timeout
    while True:
        cat.refresh()
        pending = [p for p in allowlist if report[p]["actions"] and cat.state(p) == "MISSING_METADATA"]
        if not pending or time.time() > deadline:
            break
        time.sleep(15)
    for p in allowlist:
        report[p]["state"] = cat.state(p)


def not_ready(report, dry_run):
    """Products that aren't ready, in review or approved. In a dry run nothing was written, so a product counts as
    blocked only if it has a gap this script can't fix, or nothing to fix while still not ready."""
    ok = READY | IN_FLIGHT | DONE
    if not dry_run:
        return [p for p, r in report.items() if r["state"] not in ok]
    return [p for p, r in report.items() if r["state"] not in ok and (r["gaps"] or not r["actions"])]


def main():
    dry_run = env_yes("DRY_RUN")
    allowlist = submit_allowlist()
    token = token_from_env()
    cat = Catalog(token, find_app_id(token))
    report = run(token, cat, allowlist, dry_run, env_yes("REPLACE_SHOTS"))
    print("\nState now:")
    for p in allowlist:
        print(f"  {p}: {report[p]['state']}")
    blocked = not_ready(report, dry_run)
    if blocked:
        print("Still not ready: " + ", ".join(blocked))
        if env_yes("STRICT"):
            sys.exit(1)


if __name__ == "__main__":
    main()

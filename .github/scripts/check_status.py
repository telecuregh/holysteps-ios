#!/usr/bin/env python3
"""
Read-only status check: prints appStoreVersions, reviewSubmissions (each item named by product id / group / version)
and every subscription, with zero mutations (GET requests only).
Each product is marked SOLD (in StoreKitManager.forSaleProductIdsByItem and submitted), or why it is never submitted.
Requires env vars: ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_P8, APP_BUNDLE_ID
"""
import os
import sys
import urllib.error

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import asc_catalog as ac  # noqa: E402
from asc_catalog import api  # noqa: E402


def main():
    token = ac.token_from_env()
    app_id = ac.find_app_id(token)
    print(f"App ID: {app_id}")
    allowlist = ac.submit_allowlist()
    cat = ac.Catalog(token, app_id)
    cat.load_versions()
    try:
        group_id = cat.target_group(allowlist)["id"]
    except SystemExit as e:
        print(f"WARNING: {e}")
        group_id = None

    print("\n== appStoreVersions (platform=IOS) ==")
    for v in cat.app_versions.values():
        a = v["attributes"]
        print(f"  id={v['id']}  versionString={a.get('versionString')}  appStoreState={a.get('appStoreState')}  "
              f"releaseType={a.get('releaseType')}")
        print(f"    build relationship: {v.get('relationships', {}).get('build', {}).get('data')}")

    print("\n== reviewSubmissions (platform=IOS) ==")
    subs = ac.list_submissions(token, app_id)
    for s in subs:
        a = s["attributes"]
        print(f"  id={s['id']}  state={a.get('state')}  submitted={a.get('submittedDate') or '-'}")

    print("\n== items on each non-COMPLETE submission ==")
    for s in subs:
        st = s["attributes"].get("state")
        if st == "COMPLETE":
            continue
        descs = [ac.describe_item(i, cat) for i in ac.list_items(token, s["id"])]
        counts = {}
        for d in descs:
            counts[d["kind"]] = counts.get(d["kind"], 0) + 1
        print(f"  Submission {s['id']} ({st}): " + ", ".join(f"{n} {k}" for k, n in sorted(counts.items())))
        ac.print_items(descs, allowlist, group_id)

    print("\n== subscriptions ==")
    for gid, g in cat.groups.items():
        print(f"  group {g['attributes'].get('referenceName')} id={gid}"
              + ("   <-- the group the app sells from" if gid == group_id else ""))
        for pid in sorted(p for p, grp in cat.group_of.items() if grp["id"] == gid):
            x = cat.by_pid[pid]
            a = x["attributes"]
            locs = api("GET", f"/subscriptions/{x['id']}/subscriptionLocalizations?limit=50", token).get("data", [])
            try:
                shot = ac.get_or_none(f"/subscriptions/{x['id']}/appStoreReviewScreenshot", token)
            except urllib.error.HTTPError:
                shot = None
            version = cat.latest_version_state(x["id"])
            sold = "SOLD" if pid in allowlist else "never submitted: " + ac.why_not_submitted(pid)
            print(f"    {pid}  name={a.get('name')}  level={a.get('groupLevel')}  state={a.get('state')}  "
                  f"period={a.get('subscriptionPeriod')}  "
                  f"locales={[l['attributes'].get('locale') + ':' + str(l['attributes'].get('state')) for l in locs]}  "
                  f"reviewShot={'yes' if shot else 'no'}  note={'yes' if a.get('reviewNote') else 'no'}"
                  + (f"  version={version}" if version else "") + f"  [{sold}]")


if __name__ == "__main__":
    main()

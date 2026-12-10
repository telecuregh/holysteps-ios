#!/usr/bin/env python3
"""Puts ONLY the subscriptions the app sells into App Review, plus their one group (HolySteps Complete).

The allowlist is read at run time from StoreKitManager.forSaleProductIdsByItem (asc_catalog.submit_allowlist):
legacy split-group products and Choose 2 are never submitted, and no other group is touched. Couple joins only once
StoreKitManager.coupleForSale is true. After submitting, the draft review submission is checked and anything the app
doesn't sell is taken out of it.
Env: ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_P8, APP_BUNDLE_ID, DRY_RUN (yes = print only).
Exits 1 if any allowlisted product could not be put in review, so a workflow stops before submitting the app without it.
"""
import os
import sys
import urllib.error

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from asc_catalog import (Catalog, DONE, IN_FLIGHT, READY, api, clean_draft, env_yes, find_app_id,  # noqa: E402
                         list_submissions, submit_allowlist, token_from_env, why_not_submitted)

EDITABLE_VERSION = ("PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED")


def plan(cat, allowlist):
    """No network: (group, to submit, already in review or approved, not ready, never submitted)."""
    group = cat.target_group(allowlist)
    to_submit, already, problems = [], [], []
    for pid in allowlist:
        st = cat.state(pid)
        if st in READY:
            to_submit.append(pid)
        elif st in IN_FLIGHT | DONE:
            already.append((pid, st))
        else:
            problems.append((pid, st))
    skipped = sorted(p for p in cat.by_pid if p not in allowlist)
    return group, to_submit, already, problems, skipped


def _body(e):
    return (getattr(e, "body", "") or "")[:300]


def _already(e):
    return e.code == 409 and "already" in _body(e).lower()


def submit_group(token, group, dry_run):
    name = group["attributes"].get("referenceName")
    if dry_run:
        print(f"group {name}: WOULD submit")
        return True
    try:
        api("POST", "/subscriptionGroupSubmissions", token, {"data": {"type": "subscriptionGroupSubmissions",
            "relationships": {"subscriptionGroup": {"data": {"type": "subscriptionGroups", "id": group["id"]}}}}})
        print(f"group {name}: submitted")
        return True
    except urllib.error.HTTPError as e:
        if _already(e):
            print(f"group {name}: already submitted")
            return True
        print(f"group {name}: HTTP {e.code} {_body(e)}")
        return False


def _draft_id(token, app_id):
    for s in list_submissions(token, app_id):
        if s["attributes"].get("state") == "READY_FOR_REVIEW":
            return s["id"]
    r = api("POST", "/reviewSubmissions", token, {"data": {"type": "reviewSubmissions", "attributes": {"platform": "IOS"},
        "relationships": {"app": {"data": {"type": "apps", "id": app_id}}}}})
    return r["data"]["id"]


def submit_version_item(token, app_id, sub):
    """App Store Connect API 4.4.1 path: add the subscription's editable version to the draft review submission.
    Uses only a version that already exists; never creates one."""
    versions = api("GET", f"/subscriptions/{sub['id']}/versions?limit=50", token).get("data", [])
    editable = [v for v in versions if v["attributes"].get("state") in EDITABLE_VERSION]
    if not editable:
        return False
    api("POST", "/reviewSubmissionItems", token, {"data": {"type": "reviewSubmissionItems", "relationships": {
        "reviewSubmission": {"data": {"type": "reviewSubmissions", "id": _draft_id(token, app_id)}},
        "subscriptionVersion": {"data": {"type": "subscriptionVersions", "id": editable[-1]["id"]}}}}})
    return True


def submit_sub(token, app_id, sub, dry_run):
    pid = sub["attributes"]["productId"]
    if dry_run:
        print(f"  sub {pid}: WOULD submit")
        return True
    try:
        api("POST", "/subscriptionSubmissions", token, {"data": {"type": "subscriptionSubmissions",
            "relationships": {"subscription": {"data": {"type": "subscriptions", "id": sub["id"]}}}}})
        print(f"  sub {pid}: submitted")
        return True
    except urllib.error.HTTPError as e:
        if _already(e):
            print(f"  sub {pid}: already submitted")
            return True
        print(f"  sub {pid}: HTTP {e.code} {_body(e)}; trying the review-submission (version) path")
    try:
        if submit_version_item(token, app_id, sub):
            print(f"  sub {pid}: added to the draft submission as a subscription version")
            return True
        print(f"  sub {pid}: no editable subscription version to add")
    except urllib.error.HTTPError as e:
        print(f"  sub {pid}: version path failed: HTTP {e.code} {_body(e)}")
    return False


def run(token, cat, allowlist, dry_run):
    """Submits the allowlisted products. Returns (ids not put in review, ids submitted now, the group)."""
    group, to_submit, already, problems, skipped = plan(cat, allowlist)
    print(f"Allowlist from StoreKitManager.forSaleProductIdsByItem ({len(allowlist)}), all in group "
          f"{group['attributes'].get('referenceName')}:")
    for pid in skipped:
        print(f"  never submitted: {pid} [{cat.state(pid)}] - {why_not_submitted(pid)}")
    for pid, st in already:
        print(f"  sub {pid}: already {st}")
    for pid, st in problems:
        print(f"  sub {pid}: state {st}, can't be submitted until its metadata is complete")
    group_ok = submit_group(token, group, dry_run)
    failed = [pid for pid, _ in problems]
    for pid in to_submit:
        if not submit_sub(token, cat.app_id, cat.by_pid[pid], dry_run):
            failed.append(pid)
    if not group_ok and to_submit and not dry_run:
        print("Retrying the group now that its subscriptions are in:")
        submit_group(token, group, dry_run)
    return failed, to_submit, group


def main():
    dry_run = env_yes("DRY_RUN")
    allowlist = submit_allowlist()
    token = token_from_env()
    cat = Catalog(token, find_app_id(token))
    cat.load_versions()
    failed, submitted, group = run(token, cat, allowlist, dry_run)
    print("\nDraft review submission after submitting:")
    _, missing = clean_draft(token, cat, allowlist, group["id"], dry_run, wait_for=submitted)
    if missing and not dry_run:
        print("Not in the draft submission: " + ", ".join(missing))
        failed += missing
    if failed:
        sys.exit("Not put in review: " + ", ".join(sorted(set(failed))))
    print("Every product the app sells is in review, approved, or (dry run) would be submitted.")


if __name__ == "__main__":
    main()

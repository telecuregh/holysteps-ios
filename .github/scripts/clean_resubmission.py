#!/usr/bin/env python3
"""Clean App Store resubmission for HolySteps iOS: one review submission holding the app version for one build plus
only the subscriptions the app sells (StoreKitManager.forSaleProductIdsByItem, via asc_catalog.submit_allowlist) and
their one group, HolySteps Complete. Legacy split-group products and Choose 2 are never submitted.

Order (the metadata check runs before the cancel, so a submission is never pulled while its replacement can't be made):
  (a) list every open review submission and name each item;
  (c) review metadata for the allowlisted products (screenshot, English review note, en-US name), then stop, with
      nothing canceled, if any of them still can't be submitted;
  (b) with CONFIRM_CANCEL=CANCEL, cancel the submission that is WAITING_FOR_REVIEW and wait until it is out of review;
  (c) metadata again for products that were locked while in review (Complete monthly/yearly);
  (d) submit the allowlisted subscriptions and the group, take anything else out of the draft, then submit the app
      version for BUILD_NUMBER with submit_review.py;
  (e) print a summary and what the owner still has to do in App Store Connect.
Env: ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_P8 (never printed), APP_BUNDLE_ID, BUILD_NUMBER, VERSION_STRING (marketing version, e.g. 1.4.412), CONFIRM_CANCEL,
DRY_RUN (default yes; anything but "no" only prints what would happen).
"""
import os
import subprocess
import sys
import time
import urllib.error

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import asc_catalog as ac  # noqa: E402
import sub_review_shots as meta  # noqa: E402
import submit_iaps  # noqa: E402
from asc_catalog import api  # noqa: E402

SUMMARY = []


def note(line):
    SUMMARY.append(line)
    print(line)


def step(title):
    print(f"\n== {title} ==")


def show_submissions(token, cat, allowlist, group_id):
    subs = ac.list_submissions(token, cat.app_id)
    open_subs = [s for s in subs if s["attributes"].get("state") != "COMPLETE"]
    print(f"  {len(subs)} iOS review submissions, {len(open_subs)} not complete")
    for s in open_subs:
        a = s["attributes"]
        descs = [ac.describe_item(i, cat) for i in ac.list_items(token, s["id"])]
        kinds = {}
        for d in descs:
            kinds[d["kind"]] = kinds.get(d["kind"], 0) + 1
        print(f"  submission {s['id']}  state={a.get('state')}  submitted={a.get('submittedDate') or '-'}  "
              + ", ".join(f"{n} {k}" for k, n in sorted(kinds.items())))
        ac.print_items(descs, allowlist, group_id, indent="      ")
        bad = [d for d in descs if not ac.item_allowed(d, allowlist, group_id)]
        if bad:
            print(f"      -> {len(bad)} item(s) the app doesn't sell")
    return subs


def wait_submission_out(token, sid, timeout=420):
    deadline = time.time() + timeout
    while True:
        try:
            st = api("GET", f"/reviewSubmissions/{sid}", token)["data"]["attributes"].get("state", "")
        except urllib.error.HTTPError as e:
            if e.code == 404:  # Apple deletes a canceled submission
                return "DELETED"
            raise
        if st not in ("WAITING_FOR_REVIEW", "IN_REVIEW", "CANCELING") or time.time() > deadline:
            return st
        time.sleep(10)


def wait_released(cat, allowlist, timeout=300):
    """After a cancel, the app version and the products leave WAITING_FOR_REVIEW on Apple's own schedule."""
    deadline = time.time() + timeout
    while True:
        cat.refresh()
        versions = [v["attributes"].get("versionString") for v in cat.app_versions.values()
                    if v["attributes"].get("appStoreState") in ("WAITING_FOR_REVIEW", "IN_REVIEW")]
        products = [p for p in allowlist if cat.state(p) in ac.IN_FLIGHT]
        if (not versions and not products) or time.time() > deadline:
            return versions, products
        time.sleep(15)


def products_in_open_submissions(token, cat):
    pids = set()
    for s in ac.list_submissions(token, cat.app_id):
        if s["attributes"].get("state") != "COMPLETE":
            pids |= {ac.describe_item(i, cat)["product_id"] for i in ac.list_items(token, s["id"])}
    return pids


def outside_products_in_review(token, cat, allowlist):
    """Products the app doesn't sell that are waiting for or in review without being in any open submission."""
    inside = products_in_open_submissions(token, cat)
    return sorted(p for p in cat.by_pid if p not in allowlist and p not in inside and cat.state(p) in ac.IN_FLIGHT)


def owner_checklist(token, cat, allowlist):
    print("\nStill for the owner in App Store Connect (the API can't do these):")
    stuck = outside_products_in_review(token, cat, allowlist)
    if stuck:
        print("  - These products the app doesn't sell are still in review outside this submission. Open each under "
              "Monetization > Subscriptions and use Remove from Review (or ask App Review via Contact Us): "
              + ", ".join(stuck))
    for pid, why in ac.excluded_for_sale():
        print(f"  - {pid} was not submitted: {why}.")
    print("  - Subscriptions > Billing Grace Period: decide on and turn it on for HolySteps Complete if wanted.")
    print("  - App Privacy (nutrition labels): must match notes.txt (Health, AI providers, location, contacts).")
    print("  - Age Rating questionnaire: answer for the 13+ audience (Teen Mode) and the user-generated content.")
    print("  - Check the draft in App Review > Submissions lists one app version, HolySteps Complete and only "
          "complete.* and unified.* products before Apple picks it up.")


def main():
    dry = os.environ.get("DRY_RUN", "yes").strip().lower() != "no"
    confirm = os.environ.get("CONFIRM_CANCEL", "").strip() == "CANCEL"
    build = os.environ.get("BUILD_NUMBER", "").strip(); version = os.environ.get("VERSION_STRING", "").strip() or ("1.4.412" if build == "443" else f"1.4.{build}")
    if not build.isdigit():
        sys.exit("BUILD_NUMBER must be a build number such as 84.")
    print(f"Clean resubmission for build {build} (version {version}): "
          + ("DRY RUN, nothing is changed" if dry else "LIVE") + f"; confirm_cancel={'CANCEL' if confirm else 'not set'}")

    step("Allowlist from StoreKitManager.forSaleProductIdsByItem")
    allowlist = ac.submit_allowlist()
    for pid in allowlist:
        print(f"  {pid}")
    for pid, why in ac.excluded_for_sale():
        print(f"  not submitted: {pid} ({why})")

    token = ac.token_from_env()
    cat = ac.Catalog(token, ac.find_app_id(token))
    group = cat.target_group(allowlist)
    gid = group["id"]
    print(f"  all in one group: {group['attributes'].get('referenceName')} ({gid})")
    cat.load_versions()

    step("(a) Current review submissions")
    subs = show_submissions(token, cat, allowlist, gid)
    waiting = [s for s in subs if s["attributes"].get("state") == "WAITING_FOR_REVIEW"]
    if any(s["attributes"].get("state") == "IN_REVIEW" for s in subs):
        sys.exit("A submission is IN_REVIEW: App Review has started. This workflow doesn't pull a submission out of "
                 "active review; nothing was changed.")
    stuck = outside_products_in_review(token, cat, allowlist)
    if stuck:
        print("  Not sold and in review outside any submission: " + ", ".join(f"{p} ({cat.state(p)})" for p in stuck))

    step("Build")
    builds = api("GET", f"/builds?filter[app]={cat.app_id}&filter[version]={build}&limit=5", token).get("data", [])
    bstate = builds[0]["attributes"].get("processingState") if builds else None
    print(f"  build {build}: {bstate or 'not found'}")
    if bstate != "VALID":
        sys.exit(f"Build {build} is {bstate or 'not uploaded'}; nothing was changed.")

    step("(c) Review metadata for the products the app sells (before anything leaves review)")
    report = meta.run(token, cat, allowlist, dry)
    blocked = meta.not_ready(report, dry)
    if blocked:
        lines = [f"  {p}: {report[p]['state']}; " + ("; ".join(report[p]["gaps"]) or "still missing metadata")
                 for p in blocked]
        if not dry:
            sys.exit("Stopped before canceling anything. These can't be submitted yet:\n" + "\n".join(lines))
        note("A live run would STOP here, before canceling, because these can't be submitted yet:\n" + "\n".join(lines))

    step("(b) The submission waiting for review")
    if not waiting:
        note("No submission is waiting for review; nothing to cancel.")
    else:
        sid = waiting[0]["id"]
        if not confirm:
            msg = (f"Submission {sid} is WAITING_FOR_REVIEW and confirm_cancel is not CANCEL, so it stays; a new "
                   "submission can't be made while it waits.")
            if not dry:
                sys.exit(msg + " Only the metadata step above ran; nothing was canceled or submitted.")
            note("A live run would STOP here: " + msg)
        elif dry:
            note(f"WOULD cancel submission {sid} (PATCH canceled=true) and wait until it is out of review.")
        else:
            api("PATCH", f"/reviewSubmissions/{sid}", token, {"data": {"type": "reviewSubmissions", "id": sid,
                                                                        "attributes": {"canceled": True}}})
            st = wait_submission_out(token, sid)
            if st in ("WAITING_FOR_REVIEW", "CANCELING", "IN_REVIEW"):
                sys.exit(f"Submission {sid} is still {st}. Run this workflow again in a few minutes "
                         "(it skips the cancel once the submission is out).")
            note(f"Canceled submission {sid}: now {st}.")
            versions, products = wait_released(cat, allowlist)
            if versions:
                sys.exit("The app version is still in review after the cancel: " + ", ".join(versions)
                         + ". Run this workflow again in a few minutes.")
            if products:
                print("  Still WAITING_FOR_REVIEW after the cancel: " + ", ".join(products))
            for p in sorted(cat.by_pid):
                if p not in allowlist:
                    print(f"  not sold: {p} is now {cat.state(p)}")

    step("(c) Review metadata again (products that were locked in review)")
    if dry:
        print("  WOULD repeat the metadata step for any product that was locked in the canceled submission.")
    else:
        report = meta.run(token, cat, allowlist, False)
        blocked = meta.not_ready(report, False)
        if blocked:
            sys.exit("The old submission is out of review, but these can't be submitted yet: " + ", ".join(blocked)
                     + ". Fix them, then run this workflow again (no cancel needed).")

    step("(d) New submission: the allowlisted subscriptions, their group and the app version")
    if dry:
        todo = [p for p in allowlist if cat.state(p) not in ac.DONE]
        note(f"WOULD submit group {group['attributes'].get('referenceName')} and {len(todo)} subscriptions: "
             + ", ".join(todo))
        note("WOULD take any other subscription or group out of the draft submission.")
        note(f"WOULD run submit_review.py: build {build} on version {version}, What's New and notes.txt, then submit.")
    else:
        failed, submitted, _ = submit_iaps.run(token, cat, allowlist, False)
        draft_id, missing = ac.clean_draft(token, cat, allowlist, gid, False, wait_for=submitted)
        problems = sorted(set(failed + missing))
        if problems or not draft_id:
            sys.exit(f"Stopped before submitting the app. Draft submission {draft_id or '(none)'} is missing: "
                     + (", ".join(problems) or "everything")
                     + ". Add them in App Store Connect > App Review > Submissions, or fix and run again.")
        env = dict(os.environ, BUILD_NUMBER=build, VERSION_STRING=version, REPLACE="no", NO_SUBMIT="no")
        if subprocess.run([sys.executable, os.path.join(HERE, "submit_review.py")], env=env).returncode != 0:
            sys.exit(f"submit_review.py failed (above). Draft {draft_id} holds only the allowlisted products.")
        cat.refresh()
        cat.load_versions(force=True)
        mine = [s for s in ac.list_submissions(token, cat.app_id) if s["id"] == draft_id]
        state = mine[0]["attributes"].get("state") if mine else "?"
        descs = [ac.describe_item(i, cat) for i in ac.list_items(token, draft_id)]
        note(f"New submission {draft_id}: {state}, {len(descs)} items")
        ac.print_items(descs, allowlist, gid)
        extra = [d for d in descs if not ac.item_allowed(d, allowlist, gid)]
        present = {d["product_id"] for d in descs if d["kind"] == "subscription"}
        absent = [p for p in allowlist if p not in present and cat.state(p) not in ac.DONE]
        if extra:
            note("WARNING: items the app doesn't sell are in the submission: "
                 + ", ".join(d["product_id"] or d["name"] for d in extra))
        if absent:
            note("WARNING: not in the submission: " + ", ".join(absent))
        if not any(d["kind"] == "app version" for d in descs):
            note("WARNING: the app version isn't listed as an item; check App Store Connect.")

    step("(e) Summary")
    for line in SUMMARY:
        print("  " + line)
    owner_checklist(token, cat, allowlist)


if __name__ == "__main__":
    main()

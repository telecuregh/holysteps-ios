#!/usr/bin/env python3
"""Shared App Store Connect helpers for the HolySteps subscription scripts.

The one source of truth for what may be submitted to App Review is the app itself:
StoreKitManager.forSaleProductIdsByItem in Sources/Account/StoreKitManager.swift, read here at run time.
  * Legacy split-group products (StoreKitManager.legacyProductIdsByItem) are never submitted.
  * Choose 2 (StoreKitManager.chooseTwoProductIdsByItem) is submitted with the others while StoreKitManager.chooseTwoForSale is true
    (owner decision, Dec 17, 2026); when it is false it is never submitted.
  * Couple is submitted only once StoreKitManager.coupleForSale is true, because until then the app has no Subscribe
    button for it and App Review couldn't find the purchase (APP-STORE-SUBSCRIPTIONS.md).
test_asc_catalog.py checks this list against the canonical catalog in configure_subscription_group.py.
Secrets (ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_P8) are only read from the environment and never printed.
"""
import base64
import os
import re
import sys
import time
import urllib.error

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from submit_review import api, make_jwt  # noqa: E402

REPO = os.path.abspath(os.path.join(HERE, "..", ".."))
STOREKIT_SWIFT = os.path.join(REPO, "Sources", "Account", "StoreKitManager.swift")
REVIEW_SHOT = os.path.join(REPO, ".github", "review", "plans.png")

PREFIX = "com.holysteps.app."
SOLD_PREFIXES = (PREFIX + "complete.", PREFIX + "unified.")
CHOOSE_TWO_PREFIX = PREFIX + "choose2."

# Subscription states (the parent product) as App Store Connect reports them.
IN_FLIGHT = {"WAITING_FOR_REVIEW", "IN_REVIEW"}
DONE = {"APPROVED"}
READY = {"READY_TO_SUBMIT"}


def env_yes(name, default="no"):
    return os.environ.get(name, default).strip().lower() in ("yes", "true", "1")


# ── The allowlist, read from the app ─────────────────────────────────────────

def read_swift(path=STOREKIT_SWIFT):
    with open(path, encoding="utf-8") as f:
        return f.read()


def _block(text, name):
    m = re.search(r"static let " + re.escape(name) + r"\s*:[^=]*=\s*\[(.*?)\n\s*\]", text, re.S)
    if not m:
        raise SystemExit(f"{name} was not found in StoreKitManager.swift; refusing to guess the product list.")
    return "\n".join(line.split("//", 1)[0] for line in m.group(1).splitlines())


def for_sale_ids(text=None):
    """{plan item id: product id} exactly as StoreKitManager.forSaleProductIdsByItem lists it."""
    text = text if text is not None else read_swift()
    pairs = re.findall(r'"([^"]+)"\s*:\s*"([^"]+)"', _block(text, "forSaleProductIdsByItem"))
    if not pairs:
        raise SystemExit("StoreKitManager.forSaleProductIdsByItem is empty; refusing to submit anything.")
    return dict(pairs)


def legacy_ids(text=None):
    text = text if text is not None else read_swift()
    return set(re.findall(r'"(com\.holysteps\.app\.[^"]+)"', _block(text, "legacyProductIdsByItem")))


def choose_two_ids(text=None):
    text = text if text is not None else read_swift()
    return set(re.findall(r'"(com\.holysteps\.app\.[^"]+)"', _block(text, "chooseTwoProductIdsByItem")))


def choose_two_sale_ids(text=None):
    """{item id: product id} for Choose 2 as StoreKitManager.chooseTwoProductIdsByItem lists it."""
    text = text if text is not None else read_swift()
    return dict(re.findall(r'"([^"]+)"\s*:\s*"([^"]+)"', _block(text, "chooseTwoProductIdsByItem")))


def swift_flag(name, text=None):
    text = text if text is not None else read_swift()
    m = re.search(r"static let " + re.escape(name) + r"\s*(?::\s*Bool\s*)?=\s*(true|false)\b", text)
    if not m:
        raise SystemExit(f"StoreKitManager.{name} was not found; refusing to guess.")
    return m.group(1) == "true"


def submit_allowlist(text=None):
    """Sorted product ids that may go to App Review: the app's for-sale ids, minus Couple while coupleForSale is off.
    Exits if the Swift list ever contains a legacy, Choose 2 or non-canonical id."""
    text = text if text is not None else read_swift()
    sale = dict(for_sale_ids(text))
    couple_on = swift_flag("coupleForSale", text)
    choose_two_on = swift_flag("chooseTwoForSale", text)
    if choose_two_on:
        sale.update(choose_two_sale_ids(text))
    forbidden = legacy_ids(text) | (set() if choose_two_on else choose_two_ids(text))
    sold_prefixes = SOLD_PREFIXES + ((CHOOSE_TWO_PREFIX,) if choose_two_on else ())
    ids = sorted(pid for item, pid in sale.items() if item != "couple_yearly" or couple_on)
    bad = [p for p in ids if p in forbidden or (p.startswith(CHOOSE_TWO_PREFIX) and not choose_two_on)
           or not p.startswith(sold_prefixes)]
    if bad:
        raise SystemExit("Refusing: these ids are legacy, Choose 2 or outside HolySteps Complete: " + ", ".join(bad))
    return ids


def excluded_for_sale(text=None):
    """[(product id, reason)] for ids in forSaleProductIdsByItem that are deliberately not submitted."""
    text = text if text is not None else read_swift()
    allowed = set(submit_allowlist(text))
    return [(pid, "StoreKitManager.coupleForSale is false (no Subscribe button in the app yet)")
            for item, pid in sorted(for_sale_ids(text).items()) if pid not in allowed]


def why_not_submitted(pid, text=None):
    text = text if text is not None else read_swift()
    if (pid in choose_two_ids(text) or pid.startswith(CHOOSE_TWO_PREFIX)) and not swift_flag("chooseTwoForSale", text):
        return "Choose 2 (switched off in the app; not submitted)"
    if pid in legacy_ids(text):
        return "legacy product (kept for old subscribers; never offered or submitted)"
    for p, reason in excluded_for_sale(text):
        if p == pid:
            return reason
    return "not in StoreKitManager.forSaleProductIdsByItem"


# ── English review text for each product the app sells ────────────────────────

_PLAN = {
    "complete": ("Complete", "Complete is always one of the first two plan cards.",
                 "All four plans: Faith, Fitness, Cycle and Wellness, plus the church space."),
    "unified.calm": ("Faith", "If Faith isn't one of the first two cards, tap See all plans.",
                     "The Faith plan (faith and spiritual growth). The product ID says calm; the app and the App Store "
                     "call it Faith."),
    "unified.fitness": ("Fitness", "If Fitness isn't one of the first two cards, tap See all plans.",
                        "The Fitness plan (fitness and movement tools)."),
    "unified.cycle": ("Cycle", "If Cycle isn't one of the first two cards, tap See all plans. The Cycle card is hidden "
                      "only when the profile's gender is set to male.",
                      "The Cycle plan (cycle and women's wellness)."),
    "unified.wellness": ("Wellness", "If Wellness isn't one of the first two cards, tap See all plans. The Wellness "
                         "card is hidden only when the profile's gender is set to female.",
                         "The Wellness plan (men's wellness and strength)."),
    "choose2": ("Choose 2", "Choose 2 is between the single plans and Complete (not shown in Teen Mode). Pick two plans, then Subscribe.",
                "Exactly the two plans picked on the Choose 2 card (any two of Faith, Fitness, Cycle and Wellness)."),
    "unified.couple": ("Couple", "Tap See all plans. The Couple card is not shown in Teen Mode.",
                       "Faith, Cycle and Wellness for two people, with partner coaching."),
    "unified.family": ("Family", "Tap See all plans; Family is the last card. Family Sharing is on for this product.",
                       "All four plans for up to 6 people in one home, shared through Apple Family Sharing."),
}

# en-US display name and description, used only when a product has no en-US localization yet. The unified products
# reuse configure_subscription_group.PUBLIC_NAMES; Complete is listed here because that table doesn't have it.
_EN_US_EXTRA = {
    PREFIX + "complete.monthly": ("Complete Monthly", "All four HolySteps plans, billed monthly."),
    PREFIX + "complete.yearly": ("Complete Yearly", "All four HolySteps plans, billed yearly."),
}


def _plan_key(pid):
    rest = pid[len(PREFIX):]
    if rest.startswith("unified.choose2."): rest = rest[len("unified."):]
    return rest.rsplit(".", 1)[0], rest.rsplit(".", 1)[1]


def en_us_name(pid):
    """(display name, description) for en-US."""
    if pid in _EN_US_EXTRA:
        return _EN_US_EXTRA[pid]
    from configure_subscription_group import PUBLIC_NAMES
    return PUBLIC_NAMES[pid]["en-US"]


def review_note(pid):
    """The App Review note for one subscription, in the style of .github/review/notes.txt."""
    plan, term = _plan_key(pid)
    card, where, unlocks = _PLAN[plan]
    term_word = "Monthly" if term == "monthly" else "Yearly"
    switch = ("" if plan in ("unified.couple", "unified.family")
              else f" Set the Monthly/Yearly switch at the top to {term_word}.")
    return (
        f"WHERE: Profile > Plan and account > See plans, or tap any locked feature. {where}{switch} "
        f"Tap Subscribe on the {card} card. Restore Purchases is on the same screen.\n\n"
        f"WHAT IT UNLOCKS: {unlocks}\n\n"
        "SIGN-IN: Not required. The app makes an anonymous account on first launch, so no login is needed to buy. "
        "If the app asks for a birth month and year, any adult year shows every plan.\n\n"
        "ONE GROUP: Every plan the app sells is in the HolySteps Complete group, so a person holds one plan at a time "
        "and Apple handles upgrades and downgrades. New accounts get 7 days of full access with no payment and no "
        "auto-conversion; Subscribe stays available during that week.\n\n"
        "TEEN MODE (13 to 17): purchases go only through the App Store; with Ask to Buy the parent decides."
    )


# ── App Store Connect reads ───────────────────────────────────────────────────

def token_from_env():
    return make_jwt(os.environ["ASC_KEY_ID"], os.environ["ASC_ISSUER_ID"], os.environ["ASC_KEY_P8"])


def get_all(path, token):
    out = []
    while path:
        r = api("GET", path, token)
        out += r.get("data", [])
        nxt = (r.get("links") or {}).get("next")
        path = nxt.replace("https://api.appstoreconnect.apple.com/v1", "") if nxt else None
    return out


def find_app_id(token, bundle=None):
    bundle = bundle or os.environ.get("APP_BUNDLE_ID", "com.holysteps.app")
    apps = api("GET", f"/apps?filter[bundleId]={bundle}", token).get("data", [])
    if not apps:
        raise SystemExit(f"No app found for {bundle}")
    return apps[0]["id"]


def get_or_none(path, token):
    """GET that returns None for a 404 (for to-one relationships that may be empty)."""
    try:
        return api("GET", path, token).get("data")
    except urllib.error.HTTPError as e:
        if e.code == 404:
            return None
        raise


class Catalog:
    """Every subscription group, subscription and iOS App Store version of the app, by id and by product id."""

    def __init__(self, token, app_id):
        self.token, self.app_id = token, app_id
        self.groups, self.subs, self.by_pid, self.group_of = {}, {}, {}, {}
        self.sub_versions, self.group_versions = {}, {}
        self.refresh()

    def refresh(self):
        self.groups.clear(); self.subs.clear(); self.by_pid.clear(); self.group_of.clear()
        for g in get_all(f"/apps/{self.app_id}/subscriptionGroups?limit=50", self.token):
            self.groups[g["id"]] = g
            for s in get_all(f"/subscriptionGroups/{g['id']}/subscriptions?limit=200", self.token):
                pid = s["attributes"].get("productId")
                self.subs[s["id"]] = s
                self.by_pid[pid] = s
                self.group_of[pid] = g
        self.app_versions = {v["id"]: v for v in
                             api("GET", f"/apps/{self.app_id}/appStoreVersions?filter[platform]=IOS&limit=10",
                                 self.token).get("data", [])}

    def state(self, pid):
        s = self.by_pid.get(pid)
        return s["attributes"].get("state") if s else "NOT_IN_APP_STORE_CONNECT"

    def group_name(self, gid):
        g = self.groups.get(gid)
        return g["attributes"].get("referenceName", gid) if g else gid

    def target_group(self, allowlist):
        """The one group (HolySteps Complete) that holds every allowlisted product; exits otherwise."""
        missing = [p for p in allowlist if p not in self.by_pid]
        if missing:
            raise SystemExit("Not found in App Store Connect: " + ", ".join(missing)
                             + ". Run 'Create canonical subscriptions' first.")
        gids = {self.group_of[p]["id"] for p in allowlist}
        if len(gids) != 1:
            lines = [f"  {p}: {self.group_name(self.group_of[p]['id'])}" for p in allowlist]
            raise SystemExit("The products the app sells are not in one group:\n" + "\n".join(lines))
        return self.groups[gids.pop()]

    def load_versions(self, force=False):
        """Subscription and group versions (App Store Connect API 4.4.1+), so review items that point at a version can
        be named. Skipped quietly if this account's API doesn't offer them."""
        if (self.sub_versions or self.group_versions) and not force:
            return
        self.sub_versions.clear(); self.group_versions.clear()
        try:
            for sid, s in self.subs.items():
                for v in api("GET", f"/subscriptions/{sid}/versions?limit=50", self.token).get("data", []):
                    self.sub_versions[v["id"]] = (s, v)
            for gid, g in self.groups.items():
                for v in api("GET", f"/subscriptionGroups/{gid}/versions?limit=50", self.token).get("data", []):
                    self.group_versions[v["id"]] = (g, v)
        except urllib.error.HTTPError:
            print("  (subscription versions aren't readable with this API key; naming items by product only)")

    def latest_version_state(self, sid):
        states = [v["attributes"].get("state") for s, v in self.sub_versions.values() if s["id"] == sid]
        return states[-1] if states else None


# ── Review submissions and their items ────────────────────────────────────────

def list_submissions(token, app_id):
    return api("GET", f"/reviewSubmissions?filter[app]={app_id}&filter[platform]=IOS&limit=50", token).get("data", [])


def list_items(token, submission_id):
    return get_all(f"/reviewSubmissions/{submission_id}/items?limit=50", token)


def decode_item_id(item_id):
    """Review submission item ids are base64 of 'submission|type|resource...' (type 18 is a subscription)."""
    try:
        raw = base64.urlsafe_b64decode(item_id + "=" * (-len(item_id) % 4)).decode()
    except Exception:
        return None
    parts = raw.split("|")
    return parts if len(parts) >= 3 else None


def describe_item(item, cat):
    """{'kind', 'name', 'product_id', 'group_id', 'state', 'id'} for one review submission item."""
    out = {"id": item["id"], "state": (item.get("attributes") or {}).get("state"),
           "kind": "unknown", "name": None, "product_id": None, "group_id": None}
    ids = []
    parts = decode_item_id(item["id"])
    if parts:
        ids += parts[2:] + parts[1:2]
    for rel in (item.get("relationships") or {}).values():
        d = rel.get("data") if isinstance(rel, dict) else None
        if isinstance(d, dict) and d.get("id"):
            ids.append(d["id"])
    for rid in ids:
        if rid in cat.subs or rid in cat.sub_versions:
            s = cat.subs.get(rid) or cat.sub_versions[rid][0]
            pid = s["attributes"].get("productId")
            out.update(kind="subscription", product_id=pid, name=s["attributes"].get("name") or pid,
                       group_id=cat.group_of[pid]["id"])
            return out
        if rid in cat.groups or rid in cat.group_versions:
            g = cat.groups.get(rid) or cat.group_versions[rid][0]
            out.update(kind="subscription group", name=g["attributes"].get("referenceName"), group_id=g["id"])
            return out
        if rid in cat.app_versions:
            v = cat.app_versions[rid]
            out.update(kind="app version", name=f"{v['attributes'].get('versionString')} "
                                                f"({v['attributes'].get('appStoreState')})")
            return out
    if parts and parts[1] == "18":
        out.update(kind="subscription", name=f"subscription id {parts[2]} (not in this app's groups)")
    else:
        out["name"] = "|".join(parts) if parts else item["id"]
    return out


def item_allowed(desc, allowlist, group_id):
    if desc["kind"] == "subscription":
        return desc["product_id"] in allowlist
    if desc["kind"] == "subscription group":
        return desc["group_id"] == group_id
    return desc["kind"] == "app version"


def print_items(descs, allowlist=None, group_id=None, indent="    "):
    for d in descs:
        flag = ""
        if allowlist is not None and not item_allowed(d, allowlist, group_id):
            flag = "   <-- NOT SOLD BY THE APP"
        label = d["product_id"] or d["name"]
        extra = f" ({d['name']})" if d["product_id"] and d["name"] and d["name"] != d["product_id"] else ""
        print(f"{indent}{d['kind']}: {label}{extra}  item state={d['state']}{flag}")


def clean_draft(token, cat, allowlist, group_id, dry_run, wait_for=None, timeout=90):
    """Looks at the draft (READY_FOR_REVIEW) review submission: removes every subscription or group item the app doesn't
    sell, then reports which allowlisted products are missing from it. Returns (draft id or None, missing ids)."""
    deadline = time.time() + (0 if dry_run else timeout)
    while True:
        drafts = [s for s in list_submissions(token, cat.app_id) if s["attributes"].get("state") == "READY_FOR_REVIEW"]
        if not drafts:
            return None, sorted(wait_for or [])
        draft = drafts[0]
        descs = [describe_item(i, cat) for i in list_items(token, draft["id"])]
        present = {d["product_id"] for d in descs if d["kind"] == "subscription"}
        missing = sorted(set(wait_for or []) - present)
        if not missing or time.time() >= deadline:
            break
        time.sleep(10)
    print(f"  Draft submission {draft['id']}:")
    print_items(descs, allowlist, group_id)
    for d in descs:
        if item_allowed(d, allowlist, group_id) or d["kind"] == "unknown":
            continue
        if dry_run:
            print(f"    WOULD remove {d['product_id'] or d['name']} from the draft")
            continue
        try:
            api("DELETE", f"/reviewSubmissionItems/{d['id']}", token)
            print(f"    removed {d['product_id'] or d['name']} from the draft")
        except urllib.error.HTTPError as e:
            print(f"    could not remove {d['product_id'] or d['name']}: HTTP {e.code}")
    return draft["id"], missing

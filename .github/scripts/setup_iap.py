#!/usr/bin/env python3
"""
Idempotent setup of every HolySteps auto-renewable subscription in App Store Connect so each one
reaches READY_TO_SUBMIT. Never submits anything for review and never touches versions or builds.

Env: ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_P8 (never printed), APP_ID (default 6839025082).
"""
import os, sys, time, json, hashlib, base64
import requests

APP_ID = os.environ.get("APP_ID", "6839025082")
P = "com.holysteps.app."
SHOT = os.path.join(os.path.dirname(__file__), "..", "assets", "review_screenshot.png")

# group reference name -> (group display name, [subscriptions])
# subscription: (productId suffix, period, reference name if created, display name, description, USD price, review plan name)
GROUPS = {
    "HolySteps Complete": ("HolySteps Complete", [
        ("complete.monthly", "ONE_MONTH", "Complete Monthly", "HolySteps Complete", "All four plans: faith, fitness, mind & cycle", "15.00", "Complete (Faith, Fitness, Cycle and Wellness)"),
        ("complete.yearly",  "ONE_YEAR",  "Complete Yearly",  "HolySteps Complete", "All four plans: faith, fitness, mind & cycle", "100.00", "Complete (Faith, Fitness, Cycle and Wellness)"),
    ]),
    "HolySteps Calm": ("HolySteps Faith", [
        ("calm.monthly", "ONE_MONTH", "Calm Monthly", "HolySteps Faith", "Sermons, devotionals, audio prayer & more", "10.00", "Faith"),
        ("calm.yearly",  "ONE_YEAR",  "Calm Yearly",  "HolySteps Faith", "Sermons, devotionals, audio prayer & more", "60.00", "Faith"),
    ]),
    "HolySteps Fitness": ("HolySteps Fitness", [
        ("fitness.monthly", "ONE_MONTH", "Fitness Monthly", "HolySteps Fitness", "Workouts, walks, form coach & challenges", "10.00", "Fitness"),
        ("fitness.yearly",  "ONE_YEAR",  "Fitness Yearly",  "HolySteps Fitness", "Workouts, walks, form coach & challenges", "60.00", "Fitness"),
    ]),
    "HolySteps Cycle": ("HolySteps Cycle", [
        ("cycle.monthly", "ONE_MONTH", "Cycle Monthly", "HolySteps Cycle", "Cycle, fertility, pregnancy & postpartum", "10.00", "Cycle"),
        ("cycle.yearly",  "ONE_YEAR",  "Cycle Yearly",  "HolySteps Cycle", "Cycle, fertility, pregnancy & postpartum", "30.00", "Cycle"),
    ]),
    "HolySteps Wellness": ("HolySteps Wellness", [
        ("wellness.monthly", "ONE_MONTH", "Wellness Monthly", "HolySteps Wellness", "Men's wellness, mind & sleep tools", "10.00", "Wellness"),
        ("wellness.yearly",  "ONE_YEAR",  "Wellness Yearly",  "HolySteps Wellness", "Men's wellness, mind & sleep tools", "35.00", "Wellness"),
    ]),
    "HolySteps Couple": ("HolySteps Couple", [
        ("couple.yearly", "ONE_YEAR", "Couple Yearly", "HolySteps Couple", "Faith, Cycle & Wellness for two people", "89.99", "Couple (Faith, Cycle and Wellness for two people)"),
    ]),
    "HolySteps Family": ("HolySteps Family", [
        ("family.yearly", "ONE_YEAR", "Family Yearly", "HolySteps Family", "All four plans for up to 6 family members", "140.00", "Family (all four plans for up to 6 family members)"),
    ]),
}
NEW_GROUPS = {"HolySteps Couple", "HolySteps Family"}

# ── auth / http ──────────────────────────────────────────────────────────────
def _b64url(b): return base64.urlsafe_b64encode(b).rstrip(b"=").decode()

def make_jwt():
    from cryptography.hazmat.primitives.serialization import load_pem_private_key
    from cryptography.hazmat.primitives.asymmetric.ec import ECDSA
    from cryptography.hazmat.primitives.hashes import SHA256
    from cryptography.hazmat.primitives.asymmetric.utils import decode_dss_signature
    h = _b64url(json.dumps({"alg": "ES256", "kid": os.environ["ASC_KEY_ID"], "typ": "JWT"}).encode())
    now = int(time.time())
    p = _b64url(json.dumps({"iss": os.environ["ASC_ISSUER_ID"], "iat": now, "exp": now + 1150, "aud": "appstoreconnect-v1"}).encode())
    key = load_pem_private_key(os.environ["ASC_KEY_P8"].encode(), password=None)
    r, s = decode_dss_signature(key.sign(f"{h}.{p}".encode(), ECDSA(SHA256())))
    return f"{h}.{p}.{_b64url(r.to_bytes(32, 'big') + s.to_bytes(32, 'big'))}"

_tok = {"t": None, "at": 0}
def token():
    if not _tok["t"] or time.time() - _tok["at"] > 900:
        _tok["t"], _tok["at"] = make_jwt(), time.time()
    return _tok["t"]

class ApiError(Exception):
    def __init__(self, code, body): super().__init__(f"HTTP {code}: {body[:1500]}"); self.code, self.body = code, body

S = requests.Session()
def api(method, path, body=None, quiet=False):
    url = path if path.startswith("http") else "https://api.appstoreconnect.apple.com" + (path if path.startswith("/v") else "/v1" + path)
    for attempt in range(5):
        r = S.request(method, url, json=body, headers={"Authorization": f"Bearer {token()}"}, timeout=90)
        if r.status_code == 429 or r.status_code >= 500:
            time.sleep(5 * (attempt + 1)); continue
        break
    if r.status_code >= 400:
        if not quiet: print(f"  ! {method} {path} -> {r.status_code} {r.text[:1500]}")
        raise ApiError(r.status_code, r.text)
    return r.json() if r.content else {}

def get_all(path):
    out, inc, nxt = [], [], path
    while nxt:
        j = api("GET", nxt)
        d = j.get("data", [])
        out += d if isinstance(d, list) else [d]
        inc += j.get("included", [])
        nxt = (j.get("links") or {}).get("next")
    return out, inc

def rel(t, i): return {"data": {"type": t, "id": i}}

problems = []
def step(label, fn):
    try: return fn()
    except ApiError as e:
        problems.append(f"{label}: {e}")
        print(f"  !! {label} failed")
        return None

# ── steps ────────────────────────────────────────────────────────────────────
def ensure_group(ref):
    groups, _ = get_all(f"/apps/{APP_ID}/subscriptionGroups?limit=50")
    for g in groups:
        if g["attributes"]["referenceName"] == ref: return g["id"]
    if ref not in NEW_GROUPS:
        problems.append(f"group {ref} not found"); return None
    print(f"  + creating group {ref}")
    j = api("POST", "/subscriptionGroups", {"data": {"type": "subscriptionGroups",
        "attributes": {"referenceName": ref}, "relationships": {"app": rel("apps", APP_ID)}}})
    return j["data"]["id"]

def ensure_group_loc(gid, name):
    locs, _ = get_all(f"/subscriptionGroups/{gid}/subscriptionGroupLocalizations")
    for l in locs:
        if l["attributes"]["locale"] == "en-US":
            a = l["attributes"]
            if a.get("name") != name or a.get("customAppName") != "HolySteps":
                api("PATCH", f"/subscriptionGroupLocalizations/{l['id']}", {"data": {"type": "subscriptionGroupLocalizations",
                    "id": l["id"], "attributes": {"name": name, "customAppName": "HolySteps"}}})
                print(f"  ~ group loc updated ({name})")
            return
    api("POST", "/subscriptionGroupLocalizations", {"data": {"type": "subscriptionGroupLocalizations",
        "attributes": {"locale": "en-US", "name": name, "customAppName": "HolySteps"},
        "relationships": {"subscriptionGroup": rel("subscriptionGroups", gid)}}})
    print(f"  + group loc en-US ({name})")

def ensure_sub(gid, pid, period, ref, note):
    subs, _ = get_all(f"/subscriptionGroups/{gid}/subscriptions?limit=50")
    for s in subs:
        if s["attributes"]["productId"] == pid:
            if s["attributes"].get("reviewNote") != note:
                api("PATCH", f"/subscriptions/{s['id']}", {"data": {"type": "subscriptions", "id": s["id"], "attributes": {"reviewNote": note}}})
                print("  ~ review note set")
            return s["id"]
    print(f"  + creating subscription {pid}")
    j = api("POST", "/subscriptions", {"data": {"type": "subscriptions",
        "attributes": {"name": ref, "productId": pid, "subscriptionPeriod": period, "familySharable": True,
                       "reviewNote": note, "groupLevel": 1},
        "relationships": {"group": rel("subscriptionGroups", gid)}}})
    return j["data"]["id"]

def ensure_sub_loc(sid, name, desc):
    assert len(name) <= 30 and len(desc) <= 45, (name, desc)
    locs, _ = get_all(f"/subscriptions/{sid}/subscriptionLocalizations")
    for l in locs:
        if l["attributes"]["locale"] == "en-US":
            if l["attributes"].get("name") != name or l["attributes"].get("description") != desc:
                api("PATCH", f"/subscriptionLocalizations/{l['id']}", {"data": {"type": "subscriptionLocalizations",
                    "id": l["id"], "attributes": {"name": name, "description": desc}}})
                print("  ~ localization updated")
            return
    api("POST", "/subscriptionLocalizations", {"data": {"type": "subscriptionLocalizations",
        "attributes": {"locale": "en-US", "name": name, "description": desc},
        "relationships": {"subscription": rel("subscriptions", sid)}}})
    print("  + localization en-US")

_territories = []
def territories():
    if not _territories:
        t, _ = get_all("/territories?limit=200")
        _territories.extend(x["id"] for x in t)
    return _territories

def ensure_availability(sid):
    try:
        j = api("GET", f"/subscriptions/{sid}/subscriptionAvailability", quiet=True)
        if j.get("data"):
            n, _ = get_all(f"/subscriptionAvailabilities/{j['data']['id']}/availableTerritories?limit=200")
            if len(n) > 0:
                return len(n)
    except ApiError as e:
        if e.code != 404: raise
    terr = territories()
    api("POST", "/subscriptionAvailabilities", {"data": {"type": "subscriptionAvailabilities",
        "attributes": {"availableInNewTerritories": True},
        "relationships": {"subscription": rel("subscriptions", sid),
                          "availableTerritories": {"data": [{"type": "territories", "id": t} for t in terr]}}}})
    print(f"  + availability in {len(terr)} territories")
    return len(terr)

def pick_usa_point(sid, target):
    pts, _ = get_all(f"/subscriptions/{sid}/pricePoints?filter[territory]=USA&limit=8000")
    tv = float(target)
    by = {}
    for p in pts:
        try: by.setdefault(round(float(p["attributes"]["customerPrice"]), 2), p)
        except (TypeError, ValueError): pass
    if round(tv, 2) in by: return by[round(tv, 2)], False
    lower = sorted(v for v in by if v < tv and f"{v:.2f}".endswith(".99"))
    if not lower: raise RuntimeError(f"no USD price point <= {target}")
    return by[lower[-1]], True

def ensure_prices(sid, pid, target):
    existing, inc = get_all(f"/subscriptions/{sid}/prices?include=territory,subscriptionPricePoint&limit=200")
    terrs = {p["relationships"]["territory"]["data"]["id"] for p in existing if p.get("relationships", {}).get("territory", {}).get("data")}
    pp = {x["id"]: x["attributes"].get("customerPrice") for x in inc if x["type"] == "subscriptionPricePoints"}
    usa = [pp.get(p["relationships"]["subscriptionPricePoint"]["data"]["id"]) for p in existing
           if p["relationships"].get("territory", {}).get("data", {}).get("id") == "USA"]
    point, approx = pick_usa_point(sid, target)
    chosen = point["attributes"]["customerPrice"]
    if approx: problems.append(f"{pid}: no exact ${target} point, used ${chosen}")
    if "USA" not in terrs:
        api("POST", "/subscriptionPrices", {"data": {"type": "subscriptionPrices",
            "attributes": {"preserveCurrentPrice": False},
            "relationships": {"subscription": rel("subscriptions", sid),
                              "subscriptionPricePoint": rel("subscriptionPricePoints", point["id"]),
                              "territory": rel("territories", "USA")}}})
        print(f"  + USA price ${chosen}")
        time.sleep(3)
        again, _ = get_all(f"/subscriptions/{sid}/prices?include=territory&limit=200")
        terrs = {p["relationships"]["territory"]["data"]["id"] for p in again if p.get("relationships", {}).get("territory", {}).get("data")} | {"USA"}
        print(f"  = after USA price Apple shows {len(terrs)} territories priced")
    else:
        print(f"  = USA price already set: {usa}")
    eq, eqinc = get_all(f"/subscriptionPricePoints/{point['id']}/equalizations?include=territory&limit=8000")
    added = 0
    for e in eq:
        t = e.get("relationships", {}).get("territory", {}).get("data", {}).get("id")
        if not t or t in terrs: continue
        try:
            api("POST", "/subscriptionPrices", {"data": {"type": "subscriptionPrices",
                "attributes": {"preserveCurrentPrice": False},
                "relationships": {"subscription": rel("subscriptions", sid),
                                  "subscriptionPricePoint": rel("subscriptionPricePoints", e["id"]),
                                  "territory": rel("territories", t)}}}, quiet=True)
            added += 1; terrs.add(t)
        except ApiError as x:
            if x.code != 409: problems.append(f"{pid} price {t}: {x}")
    print(f"  = prices: {len(terrs)} territories ({added} added this run); USA ${chosen}")
    return chosen, usa[0] if usa else chosen

def ensure_screenshot(sid):
    try:
        j = api("GET", f"/subscriptions/{sid}/appStoreReviewScreenshot", quiet=True)
        d = j.get("data")
        if d:
            st = ((d["attributes"].get("assetDeliveryState") or {}).get("state"))
            if st in ("COMPLETE", "UPLOAD_COMPLETE"): return st
            print(f"  ~ deleting screenshot in state {st}")
            api("DELETE", f"/subscriptionAppStoreReviewScreenshots/{d['id']}")
    except ApiError as e:
        if e.code != 404: raise
    data = open(SHOT, "rb").read()
    j = api("POST", "/subscriptionAppStoreReviewScreenshots", {"data": {"type": "subscriptionAppStoreReviewScreenshots",
        "attributes": {"fileName": "review_screenshot.png", "fileSize": len(data)},
        "relationships": {"subscription": rel("subscriptions", sid)}}})
    shot = j["data"]
    for op in shot["attributes"]["uploadOperations"]:
        chunk = data[op["offset"]: op["offset"] + op["length"]]
        hdr = {h["name"]: h["value"] for h in op.get("requestHeaders", [])}
        r = requests.request(op["method"], op["url"], data=chunk, headers=hdr, timeout=120)
        r.raise_for_status()
    api("PATCH", f"/subscriptionAppStoreReviewScreenshots/{shot['id']}", {"data": {"type": "subscriptionAppStoreReviewScreenshots",
        "id": shot["id"], "attributes": {"uploaded": True, "sourceFileChecksum": hashlib.md5(data).hexdigest()}}})
    print("  + review screenshot uploaded")
    return "UPLOADED"

def main():
    print(f"App {APP_ID}")
    try:
        ag = api("GET", f"/apps/{APP_ID}?fields[apps]=name,bundleId")
        print("  ", ag["data"]["attributes"])
    except ApiError: pass
    prices = {}
    for ref, (gname, subs) in GROUPS.items():
        print(f"\n== Group {ref}")
        gid = step(f"group {ref}", lambda: ensure_group(ref))
        if not gid: continue
        step(f"group loc {ref}", lambda: ensure_group_loc(gid, gname))
        for (suf, period, sref, name, desc, price, plan) in subs:
            pid = P + suf
            print(f"-- {pid}")
            note = f"Unlocks the {plan} features in HolySteps. Purchased with StoreKit 2 in Profile > Plans."
            sid = step(f"sub {pid}", lambda: ensure_sub(gid, pid, period, sref, note))
            if not sid: continue
            step(f"loc {pid}", lambda: ensure_sub_loc(sid, name, desc))
            step(f"availability {pid}", lambda: ensure_availability(sid))
            try:
                prices[pid] = ensure_prices(sid, pid, price)
            except (ApiError, RuntimeError) as e:
                problems.append(f"prices {pid}: {e}"); print("  !! prices failed")
            try:
                step(f"screenshot {pid}", lambda: ensure_screenshot(sid))
            except requests.RequestException as e:
                problems.append(f"screenshot upload {pid}: {e}")

    print("\nWaiting 20s for Apple to recompute states…"); time.sleep(20)
    print("\n================ FINAL STATUS ================")
    print(f"{'product id':42} {'state':22} {'USA price':10} {'group'}")
    groups, _ = get_all(f"/apps/{APP_ID}/subscriptionGroups?limit=50")
    for g in groups:
        subs, _ = get_all(f"/subscriptionGroups/{g['id']}/subscriptions?limit=50")
        for s in subs:
            a = s["attributes"]
            pr = prices.get(a["productId"], ("?", "?"))
            print(f"{a['productId']:42} {a.get('state','?'):22} {str(pr[1]):10} {g['attributes']['referenceName']} (familySharable={a.get('familySharable')})")
    if problems:
        print("\nPROBLEMS:")
        for p in problems: print(" -", p)

if __name__ == "__main__":
    main()

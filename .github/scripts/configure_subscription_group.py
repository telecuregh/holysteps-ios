#!/usr/bin/env python3
"""Verify HolySteps uses one Apple subscription group, then set its upgrade levels and Women's Health names.

Apple doesn't expose an operation that moves an already-created subscription between groups. If the products are
split, this script stops without changing anything and prints the exact groups so the owner can resolve the catalog
with App Store Connect/Apple support. If they are already together, APPLY=yes makes the safe, repeatable updates.
"""
import os, sys
sys.path.insert(0, os.path.dirname(__file__))
from submit_review import make_jwt, api

LEVELS = {
    "com.holysteps.app.family.yearly": 1,
    "com.holysteps.app.couple.yearly": 2,
    "com.holysteps.app.complete.monthly": 3,
    "com.holysteps.app.complete.yearly": 3,
    "com.holysteps.app.calm.monthly": 4,
    "com.holysteps.app.calm.yearly": 4,
    "com.holysteps.app.fitness.monthly": 4,
    "com.holysteps.app.fitness.yearly": 4,
    "com.holysteps.app.cycle.monthly": 4,
    "com.holysteps.app.cycle.yearly": 4,
    "com.holysteps.app.wellness.monthly": 4,
    "com.holysteps.app.wellness.yearly": 4,
}

CYCLE_NAMES = {
    "com.holysteps.app.cycle.monthly": {
        "en-US": ("Women's Health Monthly", "Cycle, symptom and women's health tools, billed monthly."),
        "es-MX": ("Salud de la mujer mensual", "Ciclo, síntomas y herramientas de salud para la mujer, con cobro mensual."),
        "es-ES": ("Salud de la mujer mensual", "Ciclo, síntomas y herramientas de salud para la mujer, con cobro mensual."),
    },
    "com.holysteps.app.cycle.yearly": {
        "en-US": ("Women's Health Yearly", "Cycle, symptom and women's health tools, billed yearly."),
        "es-MX": ("Salud de la mujer anual", "Ciclo, síntomas y herramientas de salud para la mujer, con cobro anual."),
        "es-ES": ("Salud de la mujer anual", "Ciclo, síntomas y herramientas de salud para la mujer, con cobro anual."),
    },
}

def localize(subscription, product_id, token, apply):
    current = api("GET", f"/subscriptions/{subscription['id']}/subscriptionLocalizations?limit=50", token).get("data", [])
    by_locale = {x["attributes"].get("locale"): x for x in current}
    for locale, (name, description) in CYCLE_NAMES.get(product_id, {}).items():
        existing = by_locale.get(locale)
        print(f"  {product_id} {locale}: {name}" + ("" if apply else " (audit only)"))
        if not apply:
            continue
        attrs = {"name": name, "description": description}
        if existing:
            api("PATCH", f"/subscriptionLocalizations/{existing['id']}", token, {
                "data": {"type": "subscriptionLocalizations", "id": existing["id"], "attributes": attrs}
            })
        else:
            api("POST", "/subscriptionLocalizations", token, {
                "data": {"type": "subscriptionLocalizations", "attributes": {"locale": locale, **attrs},
                         "relationships": {"subscription": {"data": {"type": "subscriptions", "id": subscription["id"]}}}}
            })

def main():
    token = make_jwt(os.environ["ASC_KEY_ID"], os.environ["ASC_ISSUER_ID"], os.environ["ASC_KEY_P8"])
    bundle = os.environ.get("APP_BUNDLE_ID", "com.holysteps.app")
    apply = os.environ.get("APPLY", "no").lower() in ("yes", "true", "1")
    apps = api("GET", f"/apps?filter[bundleId]={bundle}", token).get("data", [])
    if not apps:
        sys.exit(f"No app found for {bundle}")
    groups = api("GET", f"/apps/{apps[0]['id']}/subscriptionGroups?limit=50", token).get("data", [])
    found, membership = {}, {}
    for group in groups:
        subscriptions = api("GET", f"/subscriptionGroups/{group['id']}/subscriptions?limit=200", token).get("data", [])
        for subscription in subscriptions:
            product_id = subscription["attributes"].get("productId")
            if product_id in LEVELS:
                found[product_id] = subscription
                membership[product_id] = (group["id"], group["attributes"].get("referenceName", ""))

    missing = sorted(set(LEVELS) - set(found))
    if missing:
        sys.exit("Missing HolySteps subscriptions: " + ", ".join(missing))
    group_ids = {group_id for group_id, _ in membership.values()}
    if len(group_ids) != 1:
        lines = [f"  {pid}: {name} ({gid})" for pid, (gid, name) in sorted(membership.items())]
        sys.exit("HolySteps subscriptions are split across groups. Apple products must be reconciled in App Store Connect/with Apple support before levels can be applied:\n" + "\n".join(lines))

    group_id = next(iter(group_ids))
    group_name = next(name for gid, name in membership.values() if gid == group_id)
    print(f"One group verified: {group_name} ({group_id}); apply={apply}")
    for product_id, level in LEVELS.items():
        subscription = found[product_id]
        current = subscription["attributes"].get("groupLevel")
        print(f"  {product_id}: level {current} -> {level}" + ("" if apply else " (audit only)"))
        if apply and current != level:
            api("PATCH", f"/subscriptions/{subscription['id']}", token, {
                "data": {"type": "subscriptions", "id": subscription["id"], "attributes": {"groupLevel": level}}
            })
        localize(subscription, product_id, token, apply)
    print("Subscription group configuration is valid." if apply else "Audit passed. Re-run with APPLY=yes to write levels and localizations.")

if __name__ == "__main__":
    main()

#!/usr/bin/env python3
"""Verify the canonical HolySteps catalog, then set upgrade levels and public plan names.

The original products in other groups are intentionally outside this catalog: they remain valid legacy entitlements,
but only the replacement products in HolySteps Complete are sold to new customers. APPLY=yes makes repeatable updates
to canonical products only; it never deletes, hides, moves or submits a subscription.
"""
import os, sys
sys.path.insert(0, os.path.dirname(__file__))
from submit_review import make_jwt, api

# Choose 2 (any two plans, $6.00 a month and $39.99 a year) is for sale (owner decision, Dec 17, 2026, the same switch as
# StoreKitManager.chooseTwoForSale in the app). Set CHOOSE_TWO_FOR_SALE=no to leave it out of what these scripts touch.
CHOOSE_TWO_FOR_SALE = os.environ.get("CHOOSE_TWO_FOR_SALE", "yes").lower() in ("yes", "true", "1")
CHOOSE_TWO_IDS = {"com.holysteps.app.choose2.monthly", "com.holysteps.app.unified.choose2.yearly"}

LEVELS = {
    "com.holysteps.app.unified.family.yearly": 1,
    "com.holysteps.app.unified.couple.yearly": 2,
    "com.holysteps.app.complete.monthly": 3,
    "com.holysteps.app.complete.yearly": 3,
    "com.holysteps.app.choose2.monthly": 4,
    "com.holysteps.app.unified.choose2.yearly": 4,
    "com.holysteps.app.unified.calm.monthly": 5,
    "com.holysteps.app.unified.calm.yearly": 5,
    "com.holysteps.app.unified.fitness.monthly": 5,
    "com.holysteps.app.unified.fitness.yearly": 5,
    "com.holysteps.app.unified.cycle.monthly": 5,
    "com.holysteps.app.unified.cycle.yearly": 5,
    "com.holysteps.app.unified.wellness.monthly": 5,
    "com.holysteps.app.unified.wellness.yearly": 5,
}
if not CHOOSE_TWO_FOR_SALE:
    LEVELS = {pid: level for pid, level in LEVELS.items() if pid not in CHOOSE_TWO_IDS}

PUBLIC_NAMES = {
    "com.holysteps.app.unified.family.yearly": {
        "en-US": ("Family Yearly", "All plans for up to six, billed yearly."),
        "es-MX": ("Familia anual", "Todos los planes hasta seis, cobro anual."),
        "es-ES": ("Familia anual", "Todos los planes hasta seis, cobro anual."),
    },
    "com.holysteps.app.unified.couple.yearly": {
        "en-US": ("Couple Yearly", "Faith, Cycle and Wellness for two, yearly."),
        "es-MX": ("Pareja anual", "Fe, Ciclo y Bienestar para dos, anual."),
        "es-ES": ("Pareja anual", "Fe, Ciclo y Bienestar para dos, anual."),
    },
    "com.holysteps.app.choose2.monthly": {
        "en-US": ("Choose 2 Monthly", "Pick any two plans, billed monthly."),
        "es-MX": ("Elige 2 mensual", "Elige dos planes, cobro mensual."),
        "es-ES": ("Elige 2 mensual", "Elige dos planes, cobro mensual."),
    },
    "com.holysteps.app.unified.choose2.yearly": {
        "en-US": ("Choose 2 Yearly", "Pick any two plans, billed yearly."),
        "es-MX": ("Elige 2 anual", "Elige dos planes, cobro anual."),
        "es-ES": ("Elige 2 anual", "Elige dos planes, cobro anual."),
    },
    "com.holysteps.app.unified.calm.monthly": {
        "en-US": ("Faith Monthly", "Faith and spiritual growth, billed monthly."),
        "es-MX": ("Fe mensual", "Fe y crecimiento espiritual, cobro mensual."),
        "es-ES": ("Fe mensual", "Fe y crecimiento espiritual, cobro mensual."),
    },
    "com.holysteps.app.unified.calm.yearly": {
        "en-US": ("Faith Yearly", "Faith and spiritual growth, billed yearly."),
        "es-MX": ("Fe anual", "Fe y crecimiento espiritual, cobro anual."),
        "es-ES": ("Fe anual", "Fe y crecimiento espiritual, cobro anual."),
    },
    "com.holysteps.app.unified.fitness.monthly": {
        "en-US": ("Fitness Monthly", "Fitness and movement tools, billed monthly."),
        "es-MX": ("Fitness mensual", "Ejercicio y movimiento, cobro mensual."),
        "es-ES": ("Fitness mensual", "Ejercicio y movimiento, cobro mensual."),
    },
    "com.holysteps.app.unified.fitness.yearly": {
        "en-US": ("Fitness Yearly", "Fitness and movement tools, billed yearly."),
        "es-MX": ("Fitness anual", "Ejercicio y movimiento, cobro anual."),
        "es-ES": ("Fitness anual", "Ejercicio y movimiento, cobro anual."),
    },
    "com.holysteps.app.unified.cycle.monthly": {
        "en-US": ("Cycle Monthly", "Cycle and women's wellness, billed monthly."),
        "es-MX": ("Ciclo mensual", "Ciclo y bienestar de la mujer, cobro mensual."),
        "es-ES": ("Ciclo mensual", "Ciclo y bienestar de la mujer, cobro mensual."),
    },
    "com.holysteps.app.unified.cycle.yearly": {
        "en-US": ("Cycle Yearly", "Cycle and women's wellness, billed yearly."),
        "es-MX": ("Ciclo anual", "Ciclo y bienestar de la mujer, cobro anual."),
        "es-ES": ("Ciclo anual", "Ciclo y bienestar de la mujer, cobro anual."),
    },
    "com.holysteps.app.unified.wellness.monthly": {
        "en-US": ("Wellness Monthly", "Men's wellness and strength, billed monthly."),
        "es-MX": ("Bienestar mensual", "Bienestar y fuerza masculina, cobro mensual."),
        "es-ES": ("Bienestar mensual", "Bienestar y fuerza masculina, cobro mensual."),
    },
    "com.holysteps.app.unified.wellness.yearly": {
        "en-US": ("Wellness Yearly", "Men's wellness and strength, billed yearly."),
        "es-MX": ("Bienestar anual", "Bienestar y fuerza masculina, cobro anual."),
        "es-ES": ("Bienestar anual", "Bienestar y fuerza masculina, cobro anual."),
    },
}

def localize(subscription, product_id, token, apply):
    current = api("GET", f"/subscriptions/{subscription['id']}/subscriptionLocalizations?limit=50", token).get("data", [])
    by_locale = {x["attributes"].get("locale"): x for x in current}
    for locale, (name, description) in PUBLIC_NAMES.get(product_id, {}).items():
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
    if not CHOOSE_TWO_FOR_SALE:
        print("Choose 2 is not for sale: its products are left out (CHOOSE_TWO_FOR_SALE=no).")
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

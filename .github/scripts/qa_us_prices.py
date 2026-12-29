"""Read-only check of the US prices for the products requested by this build."""
import os
from pathlib import Path
import re
from urllib.error import HTTPError
from submit_review import api, make_jwt

token = make_jwt(os.environ['ASC_KEY_ID'], os.environ['ASC_ISSUER_ID'], os.environ['ASC_KEY_P8'])


def get(path):
    return api('GET', path, token)


def territories(path):
    try:
        item = get(path + '/subscriptionAvailability')['data']
        base = '/subscriptionAvailabilities/' + item['id'] + '/availableTerritories'
        result = get(base + '?limit=200')
        ids = {t['id'] for t in result['data']}
        return f"USA={'USA' in ids} regions={len(ids)}"
    except HTTPError as e:
        return f"availability HTTP {e.code}"


source = Path('Sources/Account/StoreKitManager.swift').read_text()
mapping = {sku: name for name, sku in re.findall(r'"(\w+_(?:monthly|yearly))":\s*"(com\.holysteps\.app\.[^"]+)"', source)}
groups = get('/apps/6839025082/subscriptionGroups?limit=50')['data']
for group in groups:
    for sub in get(f"/subscriptionGroups/{group['id']}/subscriptions?limit=100")['data']:
        fields = sub['attributes']
        sku = fields['productId']
        if sku not in mapping:
            continue
        name = mapping.pop(sku)
        path = '/subscriptions/' + sub['id']
        response = get(path + '/prices?filter[territory]=USA&include=subscriptionPricePoint&limit=50')
        points = {p['id']: p['attributes']['customerPrice'] for p in response.get('included', [])}
        prices = []
        for price in response['data']:
            point = price['relationships']['subscriptionPricePoint']['data']['id']
            attr = price['attributes']
            prices.append(f"USD {points[point]} from {attr.get('startDate') or 'start'} preserved={attr.get('preserved')}")
        print(f"::notice::Store {name} {sku} {fields['state']} {fields.get('subscriptionPeriod')} {territories(path)} {' | '.join(prices)}", flush=True)
        if name.startswith('complete'):
            for loc in get(path + '/subscriptionLocalizations?limit=50')['data']:
                attrs = loc['attributes']
                if attrs['locale'] == 'en-US':
                    print(f"::notice::US label {name} {attrs['name']} {attrs.get('state')}")
if mapping:
    raise SystemExit('Missing products ' + ', '.join(mapping))
try:
    promos = get('/apps/6839025082/promotedPurchases?limit=50')
    print("::notice::Number of promoted purchases", len(promos['data']))
except HTTPError as e:
    print("::notice::Promotion status unavailable", e.code)

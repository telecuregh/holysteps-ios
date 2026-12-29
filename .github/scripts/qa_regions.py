"""Verify the live regional subscription catalog without changing any offer."""
from datetime import date
from decimal import Decimal
import os
from pathlib import Path
import re
from urllib.parse import urlsplit
from submit_review import api, make_jwt

token = make_jwt(os.environ['ASC_KEY_ID'], os.environ['ASC_ISSUER_ID'], os.environ['ASC_KEY_P8'])


def pages(path):
    while path:
        page = api("GET", path, token)
        yield page
        nxt = page.get('links', {}).get('next')
        if not nxt:
            return
        url = urlsplit(nxt)
        assert url.hostname == 'api.appstoreconnect.apple.com' and url.path.startswith('/v1/')
        path = url.path[3:] + '?' + url.query


def rows(path):
    for page in pages(path):
        yield from page['data']


catalog = {}
source = Path('Sources/Account/StoreKitManager.swift').read_text()
mapping = {sku: name for name, sku in re.findall(r'"(\w+_(?:monthly|yearly))":\s*"(com\.holysteps\.app\.[^"]+)"', source)}
today = date.today().isoformat()
for group in rows('/apps/6839025082/subscriptionGroups?limit=50'):
    for sub in rows(f"/subscriptionGroups/{group['id']}/subscriptions?limit=100"):
        name = mapping.get(sub['attributes']['productId'])
        if not name or name == 'couple_yearly':
            continue
        prefix = '/subscriptions/' + sub['id']
        info = api('GET', prefix + '/subscriptionAvailability', token)['data']
        available = {x['id'] for x in rows('/subscriptionAvailabilities/' + info['id'] + '/availableTerritories?limit=200')}
        current = {}
        for page in pages(prefix + '/prices?include=territory,subscriptionPricePoint&limit=200'):
            points = {x['id']: x['attributes']['customerPrice'] for x in page['included'] if x['type'] == 'subscriptionPricePoints'}
            currencies = {x['id']: x['attributes']['currency'] for x in page['included'] if x['type'] == 'territories'}
            for price in page['data']:
                attrs = price['attributes']
                start = attrs.get('startDate') or '0001-01-01'
                if attrs.get('preserved') or start > today:
                    continue
                links = price['relationships']
                region = links['territory']['data']['id']
                point = links['subscriptionPricePoint']['data']['id']
                value = Decimal(points[point])
                if region in available and (region not in current or current[region][0] < start):
                    current[region] = (start, currencies[region], value)
        if current.keys() != available:
            print(f"::error::{name} missing {sorted(available - current.keys())}")
        for region, (_, currency, value) in current.items():
            catalog.setdefault(region, {})[name] = (currency, value)

errors = []
for region, plans in catalog.items():
    if len(plans) != 13 or len(set(cur for cur, _ in plans.values())) != 1 or any(v <= 0 for _, v in plans.values()):
        errors.append((region, 'coverage/currency'))
        continue
    for term in ['monthly', 'yearly']:
        f, t, w, c, p, b = [plans[k + '_' + term][1] for k in ['faith','fitness','wellness','cycle','choose2','complete']]
        if not (f == w == c and f <= t < p < b):
            errors.append((region, term, 'tiers', [float(x) for x in (f,t,w,c,p,b)]))
    for k in ['faith','fitness','wellness','cycle','choose2','complete']:
        if plans[k + '_yearly'][1] >= 12 * plans[k + '_monthly'][1]:
            errors.append((region, k, 'annual'))
    if plans['family_yearly'][1] <= plans['complete_yearly'][1]:
        errors.append((region, 'family'))
print(f"::notice::Apple storefronts {len(catalog)}, prices {sum(map(len, catalog.values()))}, exceptions {len(errors)} {errors[:8]}")
if len(catalog) != 175 or errors:
    raise SystemExit(1)

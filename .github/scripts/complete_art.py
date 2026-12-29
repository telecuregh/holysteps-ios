"""Check both Complete promotions. Only enable after the tested iOS build has shipped."""
import hashlib
import os
from pathlib import Path
import time
import urllib.request
import urllib.error
from submit_review import api, make_jwt

app = "6839025082"
token = make_jwt(os.environ['ASC_KEY_ID'], os.environ['ASC_ISSUER_ID'], os.environ['ASC_KEY_P8'])


def get(path):
    return api("GET", path, token)['data']


def relation(kind, key):
    return {"data": {"type": kind, "id": key}}


def report_versions():
    versions = get(f"/apps/{app}/appStoreVersions?filter[platform]=IOS&limit=5")
    for version in versions[:3]:
        a = version["attributes"]
        print('::notice::iOS', a["versionString"], a['appStoreState'])
    builds = get(f"/builds?filter[app]={app}&sort=-uploadedDate&limit=3")
    print('::notice::Recent builds', [(b['attributes']['version'], b['attributes']['processingState']) for b in builds])


found = {}
for group in get(f"/apps/{app}/subscriptionGroups?limit=50"):
    for sub in get(f"/subscriptionGroups/{group['id']}/subscriptions?limit=100"):
        for term in ('monthly', 'yearly'):
            if sub["attributes"]["productId"] == "com.holysteps.app.complete." + term:
                found[term] = sub
if set(found) != {'monthly', 'yearly'}:
    raise SystemExit('Unexpected catalog')
ready = []
for term, sub in found.items():
    base = "/subscriptions/" + sub['id']
    images = get(base + "/images")
    labels = get(base + "/subscriptionLocalizations?limit=50")
    promo = get(base + "/promotedPurchase")
    art = Path("Store/Promotions/complete-" + term + ".png").read_bytes()
    digest = hashlib.md5(art).hexdigest()
    correct_image = any(x['attributes']['state'] == 'APPROVED' and x['attributes'].get('sourceFileChecksum') == digest for x in images)
    correct_label = any(x['attributes']['state'] == 'APPROVED' and x['attributes']['locale'] == 'en-US' and
                        x['attributes']['name'] == 'HolySteps Complete ' + term.title() for x in labels)
    attrs = promo["attributes"]
    print(f"::notice::{term} images {[x['attributes']['state'] for x in images]}, approved title {correct_label}, placement {attrs}")
    if (correct_image and correct_label and attrs['state'] == 'APPROVED' and attrs['visibleForAllUsers']
            and sub['attributes']['state'] == 'APPROVED'):
        ready.append(promo)

versions = get('/apps/' + app + '/appStoreVersions?filter[platform]=IOS&limit=6')
matched = False
for version in versions[:3]:
    a = version["attributes"]
    build = get('/appStoreVersions/' + version['id'] + '/build')
    number = build['attributes']['version'] if build else None
    print("::notice::iOS", a["versionString"], number, a['appStoreState'])
    if (a["versionString"] == '1.4.416' and a['appStoreState'] == 'READY_FOR_SALE'
            and number == '1235' and build['attributes']['processingState'] == 'VALID'):
        matched = True

if os.environ.get('ENABLE_COMPLETE') == 'yes':
    if not matched or len(ready) != 2:
        raise SystemExit("::error::Keep placements off until both approvals and the compatible public build are verified.")
    for promo in ready:
        if not promo["attributes"]["enabled"]:
            api('PATCH', '/promotedPurchases/' + promo['id'], token, {'data':{
                'type':'promotedPurchases','id':promo['id'],'attributes':{'enabled':True}}})
        if not get('/promotedPurchases/' + promo['id'])['attributes']['enabled']:
            raise SystemExit('Verify placement status in App Store Connect')
    print("::notice::Both Complete placements enabled")

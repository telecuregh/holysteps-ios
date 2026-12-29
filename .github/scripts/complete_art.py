"""Stage only the two HolySteps Complete images. No activation or release changes."""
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


report_versions()
found = {}
for group in get(f"/apps/{app}/subscriptionGroups?limit=50"):
    for sub in get(f"/subscriptionGroups/{group['id']}/subscriptions?limit=100"):
        for term in ('monthly', 'yearly'):
            if sub["attributes"]["productId"] == "com.holysteps.app.complete." + term:
                found[term] = sub
if set(found) != {'monthly', 'yearly'}:
    raise SystemExit('Unexpected catalog')
for term, sub in found.items():
    sid = sub['id']
    labels = get(f'/subscriptions/{sid}/subscriptionLocalizations?limit=50')
    pending = [x for x in labels if x['attributes']['state']!='APPROVED']
    desired = {'name': 'HolySteps Complete ' + term.title(), 'description': "Faith, Fitness, Women’s and Men’s Wellness"}
    if len(pending)!=1 or pending[0]['attributes']['locale']!='en-US' or pending[0]['attributes']['state']!='PREPARE_FOR_SUBMISSION':
        raise SystemExit("Other metadata pending. Preserve it.")
    draft = pending[0]
    title = draft['attributes']['name']
    if title not in ['HolySteps Complete',desired['name']] or draft['attributes']['description'] not in ['All four plans: faith, fitness, mind & cycle',desired['description']]:
        raise SystemExit("Unexpected description. Do not submit.")
    imgs = get(f'/subscriptions/{sid}/images')
    digest = hashlib.md5(Path(f"Store/Promotions/complete-{term}.png").read_bytes()).hexdigest()
    if len(imgs) != 1 or imgs[0]["attributes"].get("sourceFileChecksum") != digest:
        raise SystemExit("Keeping other product artwork unchanged")
    state = imgs[0]["attributes"]["state"]
    if state not in ['PREPARE_FOR_SUBMISSION', 'APPROVED', 'WAITING_FOR_REVIEW']:
        raise SystemExit("Cannot submit image in " + state)
    if any(draft['attributes'][k]!=v for k,v in desired.items()):
        current = api('PATCH','/subscriptionLocalizations/'+draft['id'],token,{'data':{
            'type':'subscriptionLocalizations','id':draft['id'],'attributes':desired}})['data']
        if any(current['attributes'][k]!=v for k,v in desired.items()):
            raise SystemExit('Verify Apple draft text')
    try:
        promo = get(f'/subscriptions/{sid}/promotedPurchase')
    except urllib.error.HTTPError as err:
        if err.code != 404:
            raise
        promo = None
    if not promo:
        try:
            promo = api("POST", "/promotedPurchases", token, {"data": {
                "type": "promotedPurchases",
                "attributes": {"visibleForAllUsers": True, "enabled": False},
                "relationships": {"app": relation("apps", app), "subscription": relation("subscriptions", sid)}}})["data"]
        except urllib.error.HTTPError as e:
            print(f"::warning::Cannot stage {term} placement yet, HTTP {e.code}")
    if promo:
        print("::notice::Placement", term, 'enabled', promo['attributes']['enabled'])
    if state == 'PREPARE_FOR_SUBMISSION':
        try:
            api("POST", "/subscriptionSubmissions", token, {"data": {
                "type":"subscriptionSubmissions", "relationships":{"subscription":relation("subscriptions", sid)}}})
        except urllib.error.HTTPError as err:
            import json
            print(f"::warning::{term} " + str(json.loads(err.body)['errors'][0].get('detail',''))[:175])
        time.sleep(3)
    state = get(f'/subscriptions/{sid}/images')[0]['attributes']['state']
    print('::notice::Review', term, state)

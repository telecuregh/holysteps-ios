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
    print('::notice::',term,sub["attributes"]["state"],sid, [(x["attributes"]["locale"],x["attributes"]["name"], x["attributes"]["state"]) for x in labels])
    for x in labels:
        if x['attributes']['state']!='APPROVED':
            print("::notice::",term,x['attributes']['locale'], x['attributes'].get('description'))
    imgs = get(f'/subscriptions/{sid}/images')
    print("::notice::",term,[(i['attributes']['state'],i['attributes']['fileName'], bool(i['attributes'].get('sourceFileChecksum'))) for i in imgs])

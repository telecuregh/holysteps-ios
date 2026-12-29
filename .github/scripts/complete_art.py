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


def upload(sid, name):
    file = Path("Store/Promotions") / (name + ".png")
    data = file.read_bytes()
    if data[16:24] != (1024).to_bytes(4, 'big') * 2 or data[25] != 2:
        raise ValueError('Need a 1024 px RGB PNG')
    digest = hashlib.md5(data).hexdigest()
    images = get(f"/subscriptions/{sid}/images")
    if images:
        if len(images) != 1 or images[0]['attributes'].get('sourceFileChecksum') != digest:
            raise SystemExit("Keeping existing image for " + name)
        image = images[0]
    else:
        image = api("POST", "/subscriptionImages", token, {"data": {
            "type": "subscriptionImages",
            "attributes": {"fileName": file.name, "fileSize": len(data)},
            "relationships": {"subscription": relation("subscriptions", sid)}}})["data"]
        for op in image['attributes']['uploadOperations']:
            if not op['url'].startswith('https://') or op['method'] != 'PUT':
                raise SystemExit('Apple returned an unexpected upload operation')
            part = data[op['offset']:op['offset'] + op['length']]
            headers = {x['name']: x['value'] for x in op['requestHeaders']}
            req = urllib.request.Request(op['url'], data=part, method="PUT", headers=headers)
            try:
                with urllib.request.urlopen(req, timeout=60) as r:
                    r.read()
            except Exception:
                raise SystemExit("Apple upload did not finish") from None
        image = api("PATCH", "/subscriptionImages/" + image['id'], token, {"data": {
            "type": "subscriptionImages", "id": image['id'],
            "attributes": {"uploaded": True, "sourceFileChecksum": digest}}})["data"]
    for _ in range(15):
        current = get('/subscriptionImages/' + image['id'])['attributes']
        if current['state'] not in ('AWAITING_UPLOAD','UPLOAD_COMPLETE'):
            break
        time.sleep(3)
    print('::notice::Image', name, current['state'])
    if current['state'] not in ('PREPARE_FOR_SUBMISSION', 'WAITING_FOR_REVIEW', 'APPROVED'):
        raise SystemExit('Image not ready')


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
    if sub['attributes']['state'] != 'APPROVED':
        raise SystemExit('Check product state before proceeding')
    upload(sub['id'], "complete-" + term)

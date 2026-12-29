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
for version in versions[:2]:
    a = version["attributes"]
    build = get('/appStoreVersions/' + version['id'] + '/build')
    number = build['attributes']['version'] if build else None
    print("::notice::iOS", a["versionString"], number, a['appStoreState'], a.get('releaseType'))
    if (a["versionString"] == '1.4.416' and a['appStoreState'] == 'READY_FOR_SALE'
            and number == '1235' and build['attributes']['processingState'] == 'VALID'):
        matched = True


for row in get(f"/reviewSubmissions?filter[app]={app}&filter[platform]=IOS&limit=50"):
    state=row['attributes']['state']
    if state=='COMPLETE':
        continue
    rows=get('/reviewSubmissions/'+row['id']+'/items?include=appStoreVersion,subscriptionVersion')
    print('::notice::Submission',state, len(rows),[(x['attributes']['state'], [k for k,v in x.get('relationships',{}).items() if v and v.get('data')]) for x in rows])
for attempt in range(18):
    builds = get(f"/builds?filter[app]={app}&filter[version]=1235&limit=5")
    if builds:
        build, = builds
        state = build['attributes']['processingState']
        if state != 'PROCESSING':
            details = get(f"/builds/{build['id']}/buildBetaDetail")['attributes']
            release = get(f"/builds/{build['id']}/preReleaseVersion")['attributes']
            print('::notice::Apple build',release['version'],build['attributes']['version'],state,details.get('internalBuildState'), details.get('externalBuildState'))
            if state != "VALID" or release['version'] != '1.4.416':
                raise SystemExit("Unexpected build")
            break
    time.sleep(20)
else:
    print("::notice::Apple has not yet validated 1235")

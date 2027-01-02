"""English HolySteps listing only. No builds, submissions, release or review changes."""
from asc_catalog import api, token_from_env, find_app_id
from urllib.error import HTTPError
import json
token = token_from_env()
app = find_app_id(token)
assert app == '6839025082'
copy = json.load(open('.github/store/position.json'))
def data(path):
    return api("GET", "/"+path, token)['data']
def notice(*args):
    print("::notice::"+" ".join(map(str,args)).replace('%','%25').replace('\n','%0A').replace('\r','%0D'), flush=True)
def english(path):
    rows = [x for x in data(path+'?limit=100') if x['attributes']['locale']=='en-US']
    assert len(rows)==1
    return rows[0]
def update(row, key, value):
    assert (row['type'],key) in {('appInfoLocalizations','subtitle'),('appStoreVersionLocalizations','promotionalText')}
    path = row['type']+'/'+row['id']
    notice("Prior",key,repr(row['attributes'].get(key)))
    if row['attributes'].get(key)!=value:
        try:
            api('PATCH','/'+path,token,{'data':{'type':row['type'],'id':row['id'],'attributes':{key:value}}})
        except HTTPError as e:
            if e.code not in (403,409,422): raise
            notice("Unchanged",key,e.code,json.loads(e.body)['errors'][0].get('detail','')[:220])
            return
    assert data(path)['attributes'][key]==value
    notice("Verified",key,value)
assert len(copy["subtitle"])<=30 and len(copy["promotionalText"])<=170
versions = data(f'apps/{app}/appStoreVersions?filter[platform]=IOS&limit=5')
infos = data(f'apps/{app}/appInfos?limit=20')
pending = False
for v in versions:
    a = v['attributes']
    ver, state = a['versionString'],a['appStoreState']
    if ver not in ('1.4.415','1.4.416'): continue
    notice("Version",ver,state,a.get('releaseType'))
    live = state in ('READY_FOR_DISTRIBUTION','READY_FOR_SALE')
    if ver=='1.4.416' and state in ('WAITING_FOR_REVIEW','PREPARE_FOR_SUBMISSION','READY_FOR_REVIEW','IN_REVIEW','PENDING_DEVELOPER_RELEASE'):
        b=data(f"appStoreVersions/{v['id']}/build")
        notice("Build",b['attributes']['version'])
        if b['attributes']['version']!='1242': continue
        pending=state in ('WAITING_FOR_REVIEW','PREPARE_FOR_SUBMISSION','READY_FOR_REVIEW')
    elif not live: continue
    row=english(f"appStoreVersions/{v['id']}/appStoreVersionLocalizations")
    notice(ver,"description starts",row['attributes']['description'][:130])
    if live or pending:
        update(row,'promotionalText',copy['promotionalText'])
    for x in data(f"appStoreVersionLocalizations/{row['id']}/appScreenshotSets?limit=40"):
        if 'IPHONE' in x['attributes']['screenshotDisplayType']:
            notice(ver,x['attributes']['screenshotDisplayType'],len(data(f"appScreenshotSets/{x['id']}/appScreenshots?limit=20")))
for i in infos:
    state = i['attributes'].get('appStoreState') or i['attributes'].get('state')
    if state=='REPLACED_WITH_NEW_INFO': continue
    row=english(f"appInfos/{i['id']}/appInfoLocalizations")
    notice('App info',state,row['attributes']['name'],row['attributes'].get('subtitle'))
    if pending and state in ('WAITING_FOR_REVIEW','PREPARE_FOR_SUBMISSION','READY_FOR_REVIEW','DEVELOPER_REJECTED'):
        update(row,'subtitle',copy['subtitle'])

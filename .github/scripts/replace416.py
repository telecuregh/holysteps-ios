import contextlib, os, urllib.error, json
from submit_review import make_jwt, api
token = make_jwt(*(os.environ[k] for k in ('ASC_KEY_ID','ASC_ISSUER_ID','ASC_KEY_P8')))
app='6839025082'
def call(path, method='GET', **body):
    try:
        with open(os.devnull,'w') as sink, contextlib.redirect_stderr(sink):
            return api(method,'/'+path,token,{'data':body} if body else None).get('data')
    except urllib.error.HTTPError as e:
        for error in json.loads(e.body).get('errors',[]):
            print('::notice::',method,path,error['code'],error.get('detail','')[:250] if 'ReviewDetail' not in path else '')
        raise
def ref(t,i): return {'data':{'type':t,'id':i}}
def patch(t,i,**attrs): return call(t+'/'+i,'PATCH',type=t,id=i,attributes=attrs)
def check(cond,msg):
    if not cond: raise SystemExit('::error::'+msg)
import time
for _ in range(60):
    token = make_jwt(*(os.environ[k] for k in ('ASC_KEY_ID','ASC_ISSUER_ID','ASC_KEY_P8')))
    builds=call('builds?filter[app]='+app+'&filter[version]=1233&filter[processingState]=VALID')
    if builds: break
    time.sleep(60)
b,=builds
check(b['attributes']['expired'] is False,'Expired')
bid=b['id']
check(call('builds/'+bid+'/preReleaseVersion')['attributes']['version']=='1.4.416','Unexpected version')
versions=call('apps/'+app+'/appStoreVersions?filter[platform]=IOS&limit=20')
vs={v['attributes']['versionString']:v for v in versions}
v=vs.get('1.4.416')
state=lambda x:x['attributes']['appStoreState']
vid=v['id']
path='appStoreVersions/'+vid
check(v['attributes']['releaseType']=='MANUAL','Unexpected release type')
active=('WAITING_FOR_REVIEW','IN_REVIEW')
attached=call(path+'/build')
if state(v) in active:
    if attached['id']==bid: quit()
    check(attached['attributes']['version']=='1231','Other build')
    subs=call('reviewSubmissions?filter[app]='+app+'&filter[platform]=IOS&limit=50')
    sub,=[s for s in subs if s['attributes']['state'] in active]
    item,=call('reviewSubmissions/'+sub['id']+'/items?include=appStoreVersion')
    check(item['relationships']['appStoreVersion']['data']['id']==vid,'Different submission')
    check(not any(s['attributes']['state']=='READY_FOR_REVIEW' for s in subs),'Existing draft')
    patch('reviewSubmissions',sub['id'],canceled=True)
    for _ in range(60):
        time.sleep(5)
        v=call(path)
        if state(v)=='DEVELOPER_REJECTED': break
check(state(v)=='DEVELOPER_REJECTED' and attached['attributes']['version'] in ('1231','1233'),'Check version status')
call(path,'PATCH',type='appStoreVersions',id=vid,relationships={'build':ref('builds',bid)})
check(call(path+'/build')['id']==bid and call(path)['attributes']['releaseType']=='MANUAL','Check attached build and release type')
subs=call('reviewSubmissions?filter[app]='+app+'&filter[platform]=IOS&limit=50')
drafts=[s for s in subs if s['attributes']['state']=='READY_FOR_REVIEW']
check(len(drafts)<=1,'Multiple drafts')
sub=drafts[0] if drafts else call('reviewSubmissions','POST',type='reviewSubmissions',attributes={'platform':'IOS'},relationships={'app':ref('apps',app)})
sid=sub['id']
items='reviewSubmissions/'+sid+'/items?include=appStoreVersion'
if not call(items):
    call('reviewSubmissionItems','POST',type='reviewSubmissionItems',relationships={'reviewSubmission':ref('reviewSubmissions',sid),'appStoreVersion':ref('appStoreVersions',vid)})
item,=call(items)
check(item['relationships']['appStoreVersion']['data']['id']==vid,'Other submission items')
result=patch('reviewSubmissions',sid,submitted=True)
print('::notice::Apple submission',result['attributes']['state'],call(path)['attributes']['appStoreState'])
check(call(path+'/build')['id']==bid and result['attributes']['state'] in active,'Check Apple status')
print('::notice::Confirmed build 1233 submitted')

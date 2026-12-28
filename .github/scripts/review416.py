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
b,=call('builds?filter[app]='+app+'&filter[version]=1231&filter[processingState]=VALID')
bid=b['id']
check(call('builds/'+bid+'/preReleaseVersion')['attributes']['version']=='1.4.416','Unexpected version')
versions=call('apps/'+app+'/appStoreVersions?filter[platform]=IOS&limit=20')
vs={v['attributes']['versionString']:v for v in versions}
v=vs.get('1.4.416')
state=lambda x:x['attributes']['appStoreState']
print('::notice::Valid build 1231',[(k,state(x)) for k,x in list(vs.items())[:3]])
if v and state(v) in ('WAITING_FOR_REVIEW','IN_REVIEW'):
    check(call('appStoreVersions/'+v['id']+'/build')['id']==bid,'Other build in review')
    quit()
check(not any(state(x) in ('WAITING_FOR_REVIEW','IN_REVIEW','PENDING_DEVELOPER_RELEASE','PENDING_APPLE_RELEASE') for x in versions),'Other review pending')
if not v:
    v=call('appStoreVersions','POST',type='appStoreVersions',attributes=dict(platform='IOS',versionString='1.4.416',releaseType='MANUAL'),relationships={'app':ref('apps',app)})
vid=v['id']
path='appStoreVersions/'+vid
check(state(v) in ('PREPARE_FOR_SUBMISSION','READY_FOR_REVIEW'),'Check version status')
if state(v)=='PREPARE_FOR_SUBMISSION':
    call(path,'PATCH',type='appStoreVersions',id=vid,attributes={'releaseType':'MANUAL'},relationships={'build':ref('builds',bid)})
    notes={'es':'Copia tus oraciones, diario de fe, días de lectura y tablero de visión entre teléfonos mediante un código QR en la misma red Wi-Fi. La imagen de inicio se adapta a tu perfil.',
           'de':'Übertrage Gebete, Glaubenstagebuch, Lesetage und Vision Board per QR-Code im selben WLAN. Das Startbild passt sich deinem Profil an.',
           'it':'Trasferisci preghiere, diario di fede, giorni di lettura e bacheca degli obiettivi tramite codice QR sulla stessa rete Wi-Fi. La schermata iniziale si adatta al tuo profilo.'}
    for loc in call(path+'/appStoreVersionLocalizations?limit=100'):
        lang=loc['attributes']['locale'].split('-')[0]
        patch('appStoreVersionLocalizations',loc['id'],whatsNew=notes.get(lang,'Copy prayers, faith journal entries, reading days and your Vision Board between phones using a QR code on the same Wi-Fi. Your Home image now matches your profile.'))
    prior=call('appStoreVersions/'+vs['1.4.415']['id']+'/appStoreReviewDetail')['attributes']
    keys=['demoAccountName','demoAccountPassword','demoAccountRequired','contactFirstName','contactLastName','contactPhone','contactEmail']
    attrs={k:prior[k] for k in keys if prior.get(k) is not None}
    check(attrs.get('demoAccountName')=='hs.playreview' and attrs.get('demoAccountPassword'),'Check previous review login')
    attrs['notes']='Sign in with the review account. Phone transfer is optional under Profile > Transfer between phones. Use two devices on the same Wi-Fi signed into the same account. Show the QR on the old phone and scan on the new phone. Only selected records are copied.'
    detail=call(path+'/appStoreReviewDetail')
    if detail: patch('appStoreReviewDetails',detail['id'],**attrs)
    else: call('appStoreReviewDetails','POST',type='appStoreReviewDetails',attributes=attrs,relationships={'appStoreVersion':ref('appStoreVersions',vid)})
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

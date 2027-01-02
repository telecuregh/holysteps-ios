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
    builds=call('builds?filter[app]='+app+'&filter[version]=1244&filter[processingState]=VALID')
    if builds: break
    if not _ % 5: print('::notice::Waiting for Apple to process build 1244', flush=True)
    time.sleep(60)
check(len(builds)==1,'Expected one valid build 1244')
b,=builds
check(b['attributes']['version']=='1244' and b['attributes']['processingState']=='VALID', 'Unexpected build')
check(b['attributes']['expired'] is False,'Expired')
bid=b['id']
check(call('builds/'+bid+'/preReleaseVersion')['attributes']['version']=='1.4.416','Unexpected version')
for attempt in range(30):
    detail = call('builds/'+bid+'/buildBetaDetail')
    if detail and detail['attributes']['internalBuildState']=='IN_BETA_TESTING' and detail['attributes']['externalBuildState']=='READY_FOR_BETA_SUBMISSION':
        print('::notice::Apple confirmed valid TestFlight build 1244, version 1.4.416')
        break
    time.sleep(30)
    token = make_jwt(*(os.environ[k] for k in ('ASC_KEY_ID','ASC_ISSUER_ID','ASC_KEY_P8')))
else:
    check(False, 'Build 1244 is not ready for beta testing')
versions=call('apps/'+app+'/appStoreVersions?filter[platform]=IOS&limit=20')
vs={v['attributes']['versionString']:v for v in versions}
v=vs.get('1.4.416')
state=lambda x:x['attributes']['appStoreState']
vid=v['id']
path='appStoreVersions/'+vid
check(v['attributes']['releaseType']=='MANUAL','Unexpected release type')
active=('WAITING_FOR_REVIEW','IN_REVIEW')
attached=call(path+'/build')
check(attached is not None,'Unexpected empty review')
if state(v) in active:
    if attached['id']==bid:
        print('::notice::Build 1244 already submitted',state(v))
        quit()
    check(state(v)=='WAITING_FOR_REVIEW','Review already started, did not withdraw')
    check(attached['attributes']['version']=='1242','Other build')
    subs=call('reviewSubmissions?filter[app]='+app+'&filter[platform]=IOS&limit=50')
    sub,=[s for s in subs if s['attributes']['state'] in active]
    item,=call('reviewSubmissions/'+sub['id']+'/items?include=appStoreVersion')
    check(item['relationships']['appStoreVersion']['data']['id']==vid,'Different submission')
    check(not any(s['attributes']['state']=='READY_FOR_REVIEW' for s in subs),'Existing draft')
    check(sub['attributes']['state']=='WAITING_FOR_REVIEW','Review state changed')
    check(state(call(path))=='WAITING_FOR_REVIEW' and call(path+'/build')['id']==attached['id'],'Build changed')
    check(call('reviewSubmissions/'+sub['id'])['attributes']['state']=='WAITING_FOR_REVIEW','Review has begun')
    check(call(path)['attributes']['releaseType']=='MANUAL','Release mode changed')
    print('::notice::Valid 1244 ready, replacing waiting 1242 only',flush=True)
    patch('reviewSubmissions',sub['id'],canceled=True)
    for _ in range(60):
        time.sleep(5)
        v=call(path)
        if state(v)=='DEVELOPER_REJECTED':
            # The cancelled resource can immediately disappear. Query the current list.
            current_subs=call('reviewSubmissions?filter[app]='+app+'&filter[platform]=IOS&limit=50')
            if not any(s['id']==sub['id'] and s['attributes']['state'] in (*active,'CANCELING') for s in current_subs):
                break
check(state(v)=='DEVELOPER_REJECTED' and attached['attributes']['version'] in ('1242','1244'),'Check version status')
current=call(path+'/build')
check(current and current['attributes']['version'] in ('1242','1244'),'Unexpected build after withdrawal')
if current['id']!=bid:
    call(path,'PATCH',type='appStoreVersions',id=vid,relationships={'build':ref('builds',bid)})
check(call(path+'/build')['id']==bid and call(path)['attributes']['releaseType']=='MANUAL','Check attached build and release type')
notes = {
    "en": "See your day at a glance on Home. Check your steps, prayer or daily practice, energy and optional Cycle updates. Review the last seven days and feature a goal from your Vision Board. Choose your cards in Profile → Settings → Edit Home.",
    "es": "En Inicio puedes ver tus pasos, oración o práctica diaria, energía y, si quieres, el ciclo. Consulta los últimos siete días y destaca una meta de tu tablero. Elige tus tarjetas en Perfil → Ajustes → Editar inicio.",
    "it": "Nella schermata Home trovi passi, preghiera o pratica quotidiana, energia e, se lo desideri, il ciclo. Rivedi gli ultimi sette giorni e metti in evidenza un obiettivo. Scegli le schede in Profilo → Impostazioni → Modifica Home.",
    "de": "Auf der Startseite siehst du deine Schritte, dein Gebet oder deine tägliche Übung, deine Energie und auf Wunsch deinen Zyklus. Schau auf die letzten sieben Tage zurück und zeige ein Ziel deines Vision Boards. Wähle deine Karten unter Profil → Einstellungen → Startseite bearbeiten."
}
for loc in call(path+'/appStoreVersionLocalizations?limit=50'):
    attrs=loc['attributes']
    note=notes.get(attrs['locale'].split('-')[0])
    previous=(attrs.get('whatsNew') or '').strip()
    if note and note not in previous:
        updated=(note+'\n\n'+previous).strip()
        check(len(updated) <= 4000, 'Would truncate existing release notes')
        patch('appStoreVersionLocalizations',loc['id'],whatsNew=updated)
subs=call('reviewSubmissions?filter[app]='+app+'&filter[platform]=IOS&limit=50')
drafts=[s for s in subs if s['attributes']['state']=='READY_FOR_REVIEW']
check(len(drafts)<=1,'Multiple drafts')
check(not any(s['attributes']['state'] in active for s in subs),'Different pending review')
sub=drafts[0] if drafts else call('reviewSubmissions','POST',type='reviewSubmissions',attributes={'platform':'IOS'},relationships={'app':ref('apps',app)})
sid=sub['id']
items='reviewSubmissions/'+sid+'/items?include=appStoreVersion'
if not call(items):
    call('reviewSubmissionItems','POST',type='reviewSubmissionItems',relationships={'reviewSubmission':ref('reviewSubmissions',sid),'appStoreVersion':ref('appStoreVersions',vid)})
item,=call(items)
check(item['relationships']['appStoreVersion']['data']['id']==vid,'Other submission items')
check(call(path+'/build')['id']==bid and call(path)['attributes']['releaseType']=='MANUAL','Build changed before submission')
result=patch('reviewSubmissions',sid,submitted=True)
print('::notice::Apple submission',result['attributes']['state'],call(path)['attributes']['appStoreState'])
check(call(path+'/build')['id']==bid and result['attributes']['state'] in active,'Check Apple status')
print('::notice::Confirmed build 1244 submitted for iOS 1.4.416 with manual release')

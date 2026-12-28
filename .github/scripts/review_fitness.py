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
    builds=call('builds?filter[app]='+app+'&filter[version]=1234&filter[processingState]=VALID')
    if builds: break
    if not _ % 5: print('::notice::Waiting for Apple to process build 1234', flush=True)
    time.sleep(60)
check(len(builds)==1,'Expected one valid build 1234')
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
check(attached is not None,'Unexpected empty review')
if state(v) in active:
    if attached['id']==bid:
        print('::notice::Build 1234 already submitted',state(v))
        quit()
    check(state(v)=='WAITING_FOR_REVIEW','Review already started, did not withdraw')
    check(attached['attributes']['version']=='1233','Other build')
    subs=call('reviewSubmissions?filter[app]='+app+'&filter[platform]=IOS&limit=50')
    sub,=[s for s in subs if s['attributes']['state'] in active]
    item,=call('reviewSubmissions/'+sub['id']+'/items?include=appStoreVersion')
    check(item['relationships']['appStoreVersion']['data']['id']==vid,'Different submission')
    check(not any(s['attributes']['state']=='READY_FOR_REVIEW' for s in subs),'Existing draft')
    check(sub['attributes']['state']=='WAITING_FOR_REVIEW','Review state changed')
    check(state(call(path))=='WAITING_FOR_REVIEW' and call(path+'/build')['id']==attached['id'],'Build changed')
    print('::notice::Valid 1234 ready, replacing waiting 1233 only',flush=True)
    patch('reviewSubmissions',sub['id'],canceled=True)
    for _ in range(60):
        time.sleep(5)
        v=call(path)
        if state(v)=='DEVELOPER_REJECTED': break
check(state(v)=='DEVELOPER_REJECTED' and attached['attributes']['version'] in ('1233','1234'),'Check version status')
current=call(path+'/build')
check(current and current['attributes']['version'] in ('1233','1234'),'Unexpected build after withdrawal')
if current['id']!=bid:
    call(path,'PATCH',type='appStoreVersions',id=vid,relationships={'build':ref('builds',bid)})
check(call(path+'/build')['id']==bid and call(path)['attributes']['releaseType']=='MANUAL','Check attached build and release type')
notes={
 'en': 'Get a daily workout suggestion based on your activity and energy. Plan runs, track strength and recovery, import workouts and join private weekly challenges. Try on-device meal suggestions from a photo. This update also improves exercise video loading and retry controls.',
 'es': 'Recibe una sugerencia diaria según tu actividad y energía. Planifica carreras, registra ejercicios de fuerza y recuperación, importa entrenamientos y participa en retos semanales privados. Prueba las sugerencias de comidas a partir de fotos en tu dispositivo. También mejoramos la carga de videos de ejercicios.',
 'de': 'Dein täglicher Trainingsvorschlag berücksichtigt deine Aktivität und Energie. Plane Läufe, verfolge Krafttraining und Erholung, importiere Trainingseinheiten und nimm an privaten Wochenwettbewerben teil. Dein Gerät kann Gerichte auf Fotos vorschlagen. Übungsvideos lassen sich leichter neu laden.',
 'it': 'Ricevi un suggerimento giornaliero in base alla tua attività ed energia. Pianifica le corse, monitora forza e recupero, importa gli allenamenti e partecipa a sfide settimanali private. Prova i suggerimenti sui pasti da una foto sul dispositivo. Abbiamo migliorato il caricamento dei video degli esercizi.'
}
for loc in call(path+'/appStoreVersionLocalizations?limit=100'):
    lang=loc['attributes']['locale'].split('-')[0]
    line=notes.get(lang)
    if not line: continue
    existing=loc['attributes'].get('whatsNew') or ''
    if line not in existing and len(line)+len(existing)<3950:
        patch('appStoreVersionLocalizations',loc['id'],whatsNew=(line+'\n\n'+existing).strip())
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
check(call(path+'/build')['id']==bid and call(path)['attributes']['releaseType']=='MANUAL','Build changed before submission')
result=patch('reviewSubmissions',sid,submitted=True)
print('::notice::Apple submission',result['attributes']['state'],call(path)['attributes']['appStoreState'])
check(call(path+'/build')['id']==bid and result['attributes']['state'] in active,'Check Apple status')
print('::notice::Confirmed build 1234 submitted')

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
for v in call('apps/'+app+'/appStoreVersions?filter[platform]=IOS&limit=3'):
    b=call('appStoreVersions/'+v['id']+'/build')
    print('::notice::',v['attributes']['versionString'],v['attributes']['appStoreState'],b and b['attributes']['version'])
for b in call('builds?filter[app]='+app+'&filter[version]=1234'):
    version=call('builds/'+b['id']+'/preReleaseVersion')['attributes']['version']
    print('::notice::Build',version,b['attributes']['version'],b['attributes']['processingState'],'expired',b['attributes']['expired'])

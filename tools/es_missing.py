#!/usr/bin/env python3
"""Lists every user-visible English line in the iOS app that has no Spanish.

It copies I18n.Table.translate (Sources/Core/I18n.swift) so a line counts as translated exactly when the app would
show it in Spanish: shared packs and iOS overlays in app order, exact keys, {0} templates, and the
separator/quote/Bible-reference/leading-number fallbacks. It scans tr("…"), T("…") and the components that pass a
title/label/text straight to T() or tr() (see COMPONENTS). Interpolations become {X} and are probed as "7".

Usage: python3 -I tools/es_missing.py [repo root] [--json]     (exit 1 when something is missing)
Tests/Unit/SpanishCoverageTests.swift runs the same check in CI; ALLOW below and the test's allowlist match.
"""
import re,json,gzip,os,sys,glob
args=[a for a in sys.argv[1:] if not a.startswith('--')]
root=args[0] if args else os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
obj=json.load(gzip.open(f'{root}/Resources/es.json.gz'))
# Only registered files participate. In particular, ios_es.json is the first iOS layer, not the last.
with open(f'{root}/Sources/Core/I18n.swift', encoding='utf-8') as source:
    registry=re.search(r'static let iosSpanishFiles\s*=\s*(\[[^\]]*\])', source.read())
if not registry:
    raise ValueError('Cannot find I18n.iosSpanishFiles')
for name in json.loads(registry.group(1)):
    with open(f'{root}/Resources/{name}', encoding='utf-8') as f:
        d=json.load(f)
    fill=name in ('ios_es_faithfamily.json','ios_es_parity.json')
    for k,v in d.items():
        if not fill or k not in obj: obj[k]=v
# The certified es-419 pack fills gaps before the final overlays (I18n.entries).
if os.path.exists(f'{root}/Resources/es-419.json.gz'):
    for k,v in json.load(gzip.open(f'{root}/Resources/es-419.json.gz')).items(): obj.setdefault(k,v)
for name in ('ios_es-419.json','ios_corrections_es-419.json'):
    path=f'{root}/Resources/{name}'
    if os.path.exists(path):
        with open(path, encoding='utf-8') as f:
            obj.update(json.load(f))
ph=re.compile(r'\{(\d+)\}')
exact={};tpls=[]
for en,es in obj.items():
    if not ph.search(en): exact[en]=es;continue
    lit=sum(c.isalpha() for c in ph.sub('',en))
    if lit<2: continue
    pat='^';last=0
    for m in ph.finditer(en):
        pat+=re.escape(en[last:m.start()])+'(.+?)';last=m.end()
    pat+=re.escape(en[last:])+'$'
    tpls.append((lit,re.compile(pat,re.S),en,es))
tpls.sort(key=lambda t:-t[0])
upper={}
for en,es in exact.items(): upper.setdefault(en.upper(),es.upper())
B=[" · "," — "," – "," • ",". "];S=["\n"," · "," — "," – "," • "," | ",": ",". ",", "]
ref=re.compile(r'^((?:[1-3] )?[A-Z][a-z]+(?: of [A-Z][a-z]+| [A-Z][a-z]+)?) (\d+(?::\d+)?(?:[–-]\d+(?::\d+)?)?(?:, ?\d+(?:[–-]\d+)?)*)(.*)$',re.S)
ln=re.compile(r'^([\d.,:/+%×x-]+\s*)(\D.*)$',re.S)
def tr(s,d=0):
    if s in exact: return exact[s]
    t=s.strip()
    if len(t)!=len(s) and t:
        i=tr(t,d); return s.replace(t,i) if i!=t else s
    if len(s)>2 and ((s[0]=='"'and s[-1]=='"') or (s[0]=='\u201c' and s[-1]=='\u201d')):
        i=s[1:-1];x=tr(i,d)
        if x!=i: return s[0]+x+s[-1]
    if d>3: return s
    for _,rx,en,es in tpls:
        m=rx.match(s)
        if not m: continue
        parts=m.groups()
        if any(b in g for g in parts for b in B): continue
        done=[tr(p,d+1) for p in parts]
        return ph.sub(lambda mm: done[int(mm.group(1))] if int(mm.group(1))<len(done) else mm.group(0),es)
    if d<3:
        for sep in S:
            if sep in s:
                parts=s.split(sep);done=[p if not p.strip() else tr(p,d+1) for p in parts]
                if done!=parts: return sep.join(done)
        m=ref.match(s)
        if m and m.group(1) in exact: return exact[m.group(1)]+' '+m.group(2)+tr(m.group(3),d+1)
        m=ln.match(s)
        if m:
            r=tr(m.group(2),d+1)
            if r!=m.group(2): return m.group(1)+r
    if len(s)>1 and s==s.upper() and s!=s.lower() and s in upper: return upper[s]
    return s
# Components whose title/label/text goes straight into T() or tr().
COMPONENTS=["GoldButton","HSSheet","SectionHeader","GhostButton","ToolSection","FreedomCard","ItalicAccent","NightStat",
            "Scaffold","PartnerCard","NpButtonLabel","ChoiceSheet","AppleHealthBadge","ScanQRButton","FreedomSmallAction",
            "TeenSectionTitle","RingItem","NewParentsEntryCard","InsightBubble","PartnerBullet","SmallChip","NumberSheet"]
# Names and words that read the same in Spanish.
ALLOW={"HolySteps","Apple Health","Health Connect","iCloud","Google","Apple","Face ID","Touch ID","Wi-Fi","OK","PIN",
       "A1c","HbA1c","PSA","BMI","HRV","VO2 max","Bluetooth","GPS","PDF","Instagram","TikTok","WhatsApp","Gmail","QR",
       "YG-XXXX-XXXX"}
opener=re.compile(r'(?<![A-Za-z_.])(?:tr|T)\(\s*"|\b(?:'+"|".join(COMPONENTS)+r')\((?:title|label|text):\s*"')
def literal(src,i):
    """The literal that starts at src[i] (just after its opening quote), with each interpolation as {X}; None for a
    multi-line literal. Interpolations may hold their own strings and parentheses."""
    out=[]
    while i<len(src):
        c=src[i]
        if c=='"': return ''.join(out)
        if c=='\n': return None
        if c=='\\' and src[i+1]=='(':
            depth=1;i+=2
            while depth and i<len(src):
                if src[i]=='"':  # a string inside the interpolation
                    i+=1
                    while src[i]!='"':
                        i+=2 if src[i]=='\\' else 1
                elif src[i]=='(': depth+=1
                elif src[i]==')': depth-=1
                i+=1
            out.append('{X}');continue
        if c=='\\': out.append({'n':'\n','"':'"','t':'\t','\\':'\\'}.get(src[i+1],src[i+1]));i+=2;continue
        out.append(c);i+=1
    return None
def keyed(s):
    n=iter(range(99)); return re.sub(r'\{X\}',lambda m:'{%d}'%next(n),s)
missing={}
for f in glob.glob(f'{root}/Sources/**/*.swift',recursive=True):
    src=open(f).read()
    for m in opener.finditer(src):
        if src[m.end():m.end()+2]=='""': continue  # a multi-line literal
        s2=literal(src,m.end())
        if s2 is None: continue
        if not re.search('[A-Za-z]{3}',re.sub(r'\{X\}','',s2)): continue
        if s2.strip() in ALLOW: continue
        probe=s2.replace('{X}','7')
        if tr(probe)!=probe or probe in exact or keyed(s2) in obj: continue  # an entry equal to the English still counts
        line=src[:m.start()].count('\n')+1
        missing.setdefault(os.path.relpath(f,root),[]).append((line,s2))
tot=sum(len(v) for v in missing.values())
if '--json' in sys.argv:
    print(json.dumps(missing,ensure_ascii=False,indent=1))
else:
    print("missing",tot,"files",len(missing))
    for f,v in sorted(missing.items(),key=lambda x:-len(x[1])):
        print(f,len(v))
        for l,s in v: print("   ",l,repr(s))
sys.exit(1 if tot else 0)

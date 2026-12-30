import json,sys,hashlib,pathlib,uuid,time
box=pathlib.Path(sys.argv[2])/'Library/Application Support'
f=box/'PurlBloom/projects.json'
now=time.time()-978307200
def files(): return {p.name:hashlib.sha256(p.read_bytes()).hexdigest() for d in ('Media','Patterns') for p in sorted((box/'PurlBloom'/d).iterdir())}|{'home':hashlib.sha256((box/'home-banner.jpg').read_bytes()).hexdigest()}
def u(): return str(uuid.uuid4()).upper()
d=json.loads(f.read_text())
if sys.argv[1]=='seed':
    p=d['projects'][0]
    pic=pathlib.Path(sys.argv[3]).read_bytes()
    (box/'home-banner.jpg').write_bytes(pic)
    for n in ('Cover','Yarn'): pass
    cover,yarn=u()+'.jpg',u()+'.jpg'
    for n in (cover,yarn): (box/'PurlBloom/Media'/n).write_bytes(pic)
    p['coverFilename']=cover
    cid=p.get('selectedCounterID') or p['counters'][0]['id']
    p['weighings']=[dict(id=u(),date=now-7200,grams=100,counterID=cid,rows=1),dict(id=u(),date=now-60,grams=92,counterID=cid,rows=5)]
    d['yarns']=[dict(id=u(),name='Cumulus',brand='Fyberspates',colourway='Rose',dyeLot='',fibre='',weight='Lace',skeins=3,gramsPerSkein=50,metresPerSkein=150,location='',notes='',photoFilename=yarn,projectID=p['id'])]
    f.write_text(json.dumps(d))
elif sys.argv[1]=='save': pathlib.Path(sys.argv[3]).write_text(json.dumps(dict(state=d,files=files())))
elif sys.argv[1]=='compare':
    old=json.loads(pathlib.Path(sys.argv[3]).read_text()); bad=[]
    def cmp(a,b,at):
        if isinstance(a,dict) and isinstance(b,dict):
            for k in (a.keys()|b.keys())-{'builderVersion'}: cmp(a.get(k),b.get(k),at+'.'+k)
        elif isinstance(a,list) and isinstance(b,list) and len(a)==len(b):
            for i,(x,y) in enumerate(zip(a,b)): cmp(x,y,f'{at}[{i}]')
        elif isinstance(a,(int,float)) and isinstance(b,(int,float)) and abs(a-b)<1e-6: pass
        elif a!=b: bad.append(f'{at}: {str(a)[:200]} -> {str(b)[:200]}')
    cmp(old['state'],d,''); cmp(old['files'],files(),'files')
    p=d['projects'][0]
    print('sections',[(s['title'],s.get('rowsWorked'),s['isComplete'],(s.get('castOn') or {}).get('count')) for s in p['pattern']['steps']],'charts',[(c['name'],c['rows'],c['columns'],c['crop']) for c in p['charts']],'files',len(old['files']))
    print('DIFFERENT' if bad else 'SAME AFTER UPDATE'); print('\n'.join(bad)); sys.exit(bool(bad))
elif sys.argv[1]=='dark':
    c=json.loads(json.dumps(d['projects'][0]['charts'][0]))
    c.update(id=u(),name='Dark yarn',rows=6,columns=8,imageFilename=None,currentRow=2,currentStitch=0,repeatNumber=1,finished=False,detectionReviewed=True)
    c.pop('imageFilename'); c.pop('sourcePage',None)
    c['legend']=[dict(id='navy',mark='N',instruction='Knit 1 with colour N',wrongSideInstruction='Purl 1 with colour N',colour='1F2A44',noStitch=False),dict(id='wine',mark='W',instruction='Knit 1 with colour W',wrongSideInstruction='Purl 1 with colour W',colour='7A1E2C',noStitch=False),dict(id='pink',mark='P',instruction='Knit 1 with colour P',wrongSideInstruction='Purl 1 with colour P',colour='FFBDD6',noStitch=False)]
    c['cells']=[['navy','wine','pink'][(i//8+i%8)%3] for i in range(48)]
    p=d['projects'][0]; p['charts'].append(c)
    s=p['pattern']['steps'][-1]; s['instruction']='Work in stockinette until it measures 20 cm.'; s.pop('rowGoal',None); s.pop('castOn',None); s['isComplete']=False
    f.write_text(json.dumps(d))

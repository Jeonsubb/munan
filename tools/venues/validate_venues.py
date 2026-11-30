import json, sys, os, collections
PK={'gate','emergencyExit','elevator','ramp','stairs','concourse','seatZone','restroomAccessible','restroom','nursingRoom','wheelchairRental','strollerStorage','infoDesk','firstAid','store'}
LK={'walk','door','elevator','ramp','stairs'}
plans=sys.argv[1]; ok=True
for p in sys.argv[2:]:
    j=json.load(open(p,encoding='utf-8')); ids=[x['id'] for x in j['places']]; S=set(ids); err=[]
    if len(ids)!=len(S): err.append('duplicate place ids')
    fl={f['id'] for f in j['floors']}; src={s['id'] for s in j['sources']}
    for f in j['floors']:
        if f['planImage'] and not os.path.exists(f"{plans}/{f['planImage']}.png"): err.append('missing plan '+f['planImage'])
        if f['sourceId'] not in src: err.append('floor src '+f['id'])
    for x in j['places']:
        if x['kind'] not in PK: err.append('kind '+x['id'])
        if x['floor'] not in fl: err.append('floor '+x['id'])
        if x['sourceId'] not in src: err.append('src '+x['id'])
        if x['plan'] and not (0<=x['plan']['x']<=1 and 0<=x['plan']['y']<=1): err.append('range '+x['id'])
        for k in ('ko','en'):
            if not x['name'][k]: err.append('name '+x['id'])
            if bool(x['note']['ko'])!=bool(x['note']['en']): err.append('note pair '+x['id'])
    for l in j['links']:
        if l['from'] not in S or l['to'] not in S: err.append('link ref '+l['id'])
        if l['kind'] not in LK: err.append('link kind '+l['id'])
        if l['sourceId'] not in src: err.append('link src '+l['id'])
        if l['stepFree'] not in (True,False,None): err.append('stepFree '+l['id'])
    zid={z['id'] for z in j['seatZones']}
    for z in j['seatZones']:
        if z['placeId'] not in S: err.append('zone ref '+z['id'])
    for e in j['evacuation']:
        if e['zoneId'] not in zid: err.append('evac zone '+e['zoneId'])
        for q in [e['exitPlaceId']]+e['via']:
            if q not in S: err.append('evac ref '+q)
    kinds=collections.Counter(x['kind'] for x in j['places'])
    vt=sum(1 for x in j['places'] if x['verified']); lt=sum(1 for l in j['links'] if l['verified'])
    print(j['id'],'| places',len(ids),dict(kinds),'| verified T/F',vt,len(ids)-vt,'| links',len(j['links']),'verified T/F',lt,len(j['links'])-lt,'| zones',len(j['seatZones']),'evac',len(j['evacuation']),'| errors',err or 'none')
    ok = ok and not err
sys.exit(0 if ok else 1)

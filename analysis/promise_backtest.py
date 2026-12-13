# Store-call backtest on the contest dataset: Floor Loop's call list (fewest days left to the committed delivery date,
# ties broken by its Monte Carlo odds) against days left alone, the odds alone and other one-query rules.
# usage: python3 analysis/promise_backtest.py analysis/dataset analysis/promise_backtest.json
#   DATASET_DIR = the CSVs of isc-chlangle/sc-developer-contest-setup at the commit in src/python/floorloop/config.py
#   (analysis/get_dataset.sh downloads them). Takes about 8 minutes on one core.
# Each "case" is one open order seen at one as-of date (27 Nov, 1 Dec, 4 Dec); it missed if any line was delivered after
# the committed delivery date. The call list is the 20% of cases with the lowest odds; we report how many of them really
# missed, and AUC, with bootstrap 95% intervals (cases resampled).
import csv,collections,sys,random,math,json
from datetime import datetime as dt, timedelta as td
D=sys.argv[1]; OUT=sys.argv[2]
def rd(n): return list(csv.DictReader(open(D+'/'+n)))
P=lambda s: dt.strptime(s[:19],'%Y-%m-%d %H:%M:%S') if s and len(s)>10 else (dt.strptime(s,'%Y-%m-%d') if s else None)
so={r['ID']:r for r in rd('salesOrders.csv')}; sol=rd('salesOrderLines.csv'); sh={r['ID']:r for r in rd('salesShipments.csv')}; shl=rd('salesShipmentLines.csv')
linesBy=collections.defaultdict(list)
for l in sol: linesBy[l['OrderId']].append(l['ID'])
slb=collections.defaultdict(list)
for l in shl: slb[l['OrderLineId']].append((float(l['Quantity']),sh[l['ShipmentId']]))
def dlv_at(lid):
  ds=[P(s['DeliveryDate']) for q,s in slb[lid] if q>0 and s['DeliveryDate']]; return min(ds) if ds else None
def shp_at(lid):
  ds=[P(s['ShipDate']) for q,s in slb[lid] if q>0]; return min(ds) if ds else None
LAST=max(P(s['DeliveryDate']) for s in sh.values() if s['DeliveryDate'])
def run(T0, horizon_end, seed=7, N=1000):
  slip=[];transit=[];split=[0,0];sdel=[]
  for oid,o in so.items():
    cs=P(o['CommittedShipDate'])
    if not cs or cs> T0-td(days=5): continue
    for lid in linesBy[oid]:
      ss=slb[lid]
      if not ss: continue
      f=min(P(s['ShipDate']) for q,s in ss)
      if f<=T0: slip.append((f-cs).days)
      z=any(q==0 for q,s in ss); split[z]+=1
      g=[P(s['ShipDate']) for q,s in ss if q>0]
      if z and g and max(g)<=T0: sdel.append((min(g)-f).days)
  for s in sh.values():
    if s['DeliveryDate'] and P(s['DeliveryDate'])<=T0: transit.append((P(s['DeliveryDate'])-P(s['ShipDate'])).days)
  ps=split[1]/sum(split); sdel=sdel or [0]
  pop=[]
  for oid,o in so.items():
    if P(o['PlacedDate'])>T0: continue
    cd=P(o['CommittedDeliveryDate'])
    if not (T0<cd<=horizon_end): continue
    lids=linesBy[oid]; dl=[dlv_at(l) for l in lids]
    if all(d and d<=T0 for d in dl): continue
    pop.append((oid,o,lids,all(d and d<=cd for d in dl)))
  random.seed(seed); T0d=T0.date(); floor=T0d+td(days=1); rows=[]
  for oid,o,lids,kept in pop:
    cs=P(o['CommittedShipDate']).date(); cd=P(o['CommittedDeliveryDate']).date(); pre=[]
    nship=0; overdue=0
    for lid in lids:
      s0=shp_at(lid)
      if s0 and s0<=T0:
        s=[s for q,s in slb[lid] if q>0][0]
        if s['DeliveryDate'] and P(s['DeliveryDate'])<=T0: pre.append(('done',P(s['DeliveryDate']).date(),None))
        else:
          sd=s0.date(); c=[t for t in transit if sd+td(days=t)>T0d] or transit; pre.append(('transit',sd,c))
      else:
        pre.append(('todo',None,None)); nship+=1
        if cs<=T0d: overdue+=1
    ok=0
    for _ in range(N):
      good=True
      for k,d0,c in pre:
        if k=='done': v=d0
        elif k=='transit': v=d0+td(days=random.choice(c))
        else:
          sd=max(cs+td(days=random.choice(slip)),floor)
          if random.random()<ps: sd=sd+td(days=random.choice(sdel))
          v=sd+td(days=random.choice(transit))
        if v>cd: good=False;break
      ok+=good
    slack=(cd-T0d).days
    rows.append(dict(oid=oid,kept=int(kept),mc=ok/N,unshipped=nship,overdue=overdue,slack=slack,nlines=len(lids)))
  return rows
def auc(sc,y):
  import bisect
  pos=sorted(s for s,k in zip(sc,y) if k); neg=[s for s,k in zip(sc,y) if not k]
  if not pos or not neg: return float('nan')
  return sum((len(pos)-bisect.bisect_right(pos,b))+0.5*(bisect.bisect_right(pos,b)-bisect.bisect_left(pos,b)) for b in neg)/(len(pos)*len(neg))
def missprec(sc,y,k):  # share of the k lowest-score orders that actually missed (Sam calls k stores)
  idx=sorted(range(len(sc)),key=lambda i:(sc[i],random.random()))[:k]; return sum(1-y[i] for i in idx)/k
asof=[dt(2026,11,27,23,59),dt(2026,12,1,23,59),dt(2026,12,4,23,59)]  # each window is (T0, T0+7]; an order can appear at more than one as-of
res={}; allrows=[]
for T0 in asof:
  he=min(T0+td(days=7),LAST); rows=run(T0,he); 
  for r in rows: r['asof']=T0.strftime('%m-%d')
  allrows+=rows; print(T0, len(rows), sum(r['kept'] for r in rows), flush=True)
json.dump(allrows,open(OUT.replace('.json','_rows.json'),'w'))
y=[r['kept'] for r in allrows]
# scores: higher = more likely kept
S={'floorloop':[(10 if r['mc']>=0.9 else 0)+r['slack']+0.999*r['mc'] for r in allrows],  # the call list: orders the odds call safe (90%+) last, then days left, ties by the odds
   'days_left':[r['slack'] for r in allrows],                          # the strongest one-query rule: days left to the committed date
   'odds':[r['mc'] for r in allrows],                                  # the Monte Carlo odds alone
   'rule_unshipped':[-r['unshipped'] for r in allrows],                # lines not shipped yet
   'rule_overdue':[-(r['overdue']*10+r['unshipped']) for r in allrows], # lines past committed ship date and still not shipped
   'rule_slack_unshipped':[r['slack']-3*r['unshipped'] for r in allrows]}
K=lambda n: max(10,int(0.2*n))
def stats(idx):
  yy=[y[i] for i in idx]; out={}
  for name,sc in S.items():
    ss=[sc[i] for i in idx]; out[name]={'auc':auc(ss,yy),'miss_prec_top20pct':missprec(ss,yy,K(len(idx)))}
  return out
full=stats(list(range(len(y))))
random.seed(11); B=1000; boots=collections.defaultdict(list)
n=len(y)
for b in range(B):
  idx=[random.randrange(n) for _ in range(n)]; st=stats(idx)
  for a in S:
    for m in ('auc','miss_prec_top20pct'): boots[(a,m)].append(st[a][m])
  for a in S:
    if a=='floorloop': continue
    for m in ('auc','miss_prec_top20pct'): boots[('diff_floorloop_minus_'+a,m)].append(st['floorloop'][m]-st[a][m])
ci=lambda v: [sorted(v)[int(0.025*len(v))], sorted(v)[int(0.975*len(v))-1]]
per={}
for a in asof:
  ix=[i for i,r in enumerate(allrows) if r['asof']==a.strftime('%m-%d')]; per[a.strftime('%m-%d')]=stats(ix)
out={'per_asof_point':per,'n':n,'kept':sum(y),'base_miss_rate':1-sum(y)/n,'asof':[str(a) for a in asof],'per_asof':{a.strftime('%m-%d'):sum(1 for r in allrows if r['asof']==a.strftime('%m-%d')) for a in asof},
 'point':full,'ci95':{f'{k[0]}|{k[1]}':ci(v) for k,v in boots.items()}}
print(json.dumps(out,indent=1)); json.dump(out,open(OUT,'w'),indent=1)

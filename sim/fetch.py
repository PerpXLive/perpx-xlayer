"""Downloads every Chainlink round for four X Layer feeds into sim/data. Run from the repo root."""
import os
os.makedirs("sim/data", exist_ok=True)
import json,subprocess,sys
from concurrent.futures import ThreadPoolExecutor as T
MC='0xcA11bde05977b3631167028862bE2a173976CA11'
F=dict(BTC=('0x4D6f6488a2B3a5f7b088f276887f608a1e9805c4',1,18012),ETH=('0x8b85b50535551F8E8cDAF78dA235b5Cf1005907b',1,31780),SOL=('0xF959E1B5cA535C28aD24F7f672Bf1A93900810cF',2,9270),OKB=('0x4Ff345b18a2bF894F8627F41501FBf30d5C5e7BE',1,30142))
w=lambda v:hex(v)[2:].rjust(64,'0')
def enc(a,ids):
    off=[];body='';el=''
    for r in ids:
        off.append(len(el)//2);el+=w(int(a,16))+w(1)+w(96)+w(36)+('9a6fc8f5'+w(r)).ljust(128,'0')
    base=32*len(ids);return '0x82ad56cb'+w(32)+w(len(ids))+''.join(w(base+o) for o in off)+el
def get(job):
    s,a,ids=job
    for _ in range(4):
        o=subprocess.run(["curl","-sS","-m","25","https://rpc.xlayer.tech","-H","content-type: application/json","-d","@-"],input=json.dumps(dict(jsonrpc="2.0",id=1,method="eth_call",params=[dict(to=MC,data=enc(a,ids)),"latest"])),capture_output=True,text=True).stdout
        try:x=json.loads(o)['result'][2:]
        except Exception:continue
        g=lambda p:int(x[p*2:p*2+64],16);n=g(32);out=[]
        for i in range(n):
            p=64+g(64+32*i);
            if g(p) and g(p+64)>=160:out.append((ids[i]&(2**64-1),g(p+96+32)/1e8,g(p+96+96)))
        return s,out
    return s,None
jobs=[(s,a,[(ph<<64)+k for k in range(i,min(i+300,n+1))]) for s,(a,ph,n) in F.items() for i in range(1,n+1,300)]
R={s:[] for s in F};bad=0
with T(6) as ex:
    for s,o in ex.map(get,jobs):
        if o is None:bad+=1
        else:R[s]+=o
import datetime as D
for s,v in R.items():
    v=sorted(x for x in v if x[1]>0 and x[2]>0);json.dump(v,open(f'sim/data/{s}.json','w'));d=lambda t:D.datetime.fromtimestamp(t,D.timezone.utc).date()
    print(s,len(v),d(v[0][2]),d(v[-1][2]))
print('failed batches',bad,'of',len(jobs))

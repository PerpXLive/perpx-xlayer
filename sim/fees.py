"""Smallest daily fee that stops positions held on both sides from costing the pool money."""
from model import *
H=(1,4,12,24,72,168,720);LL=(5,10,20,30,50)
def need(tf,k,N=60000):
    # smallest daily fee (% notional) that stops Both losing the pool money at each leverage, worst over markets and holding times
    res=[]
    for L in LL:
        worst=(-9,);
        for s,(p,t,lo,hi) in D.items():
            for h in H:
                T=t[0]+rng.random(N)*(t[-1]-t[0]-h*3600);i=np.searchsorted(t,T);j=np.minimum(np.maximum(i,np.searchsorted(t,T+h*3600)),len(p)-1)
                K=k(L);a=p[i];z=p[j];m=np.minimum(a,rq(lo,i,j,np.minimum));x=np.maximum(a,rq(hi,i,j,np.maximum))
                v=np.minimum((((m/a)**K)*(1+L*(z-m)/m)+((a/x)**K)*(1+L*(x-z)/x))/2,CAP)
                d=h/24;c0,c1=0,.02
                f=lambda r:np.maximum(0,v-L*(tf+r*d)).mean()-(1+L*tf)   # open fee paid on top, close fee from payout
                if f(0)<=0:r=0
                else:
                    for _ in range(18):
                        q=(c0+c1)/2
                        if f(q)>0:c0=q
                        else:c1=q
                    r=c1
                if r>worst[0]:worst=(r,s,h)
        res.append(f'{L}x {worst[0]*100:.3f}%/d ({worst[1]} {worst[2]}h)' if len(worst)>1 else f'{L}x 0')
    return res
for tf in(.0005,.0008):
    print('trade fee each way',tf*100,'% plain     ',need(tf,lambda L:L))
    print('trade fee each way',tf*100,'% trim+5%   ',need(tf,lambda L:L*1.05+.0))
    print('trade fee each way',tf*100,'% exact trim',need(tf,lambda L:np.log(1-L*.0055)/np.log(1-.0055)))

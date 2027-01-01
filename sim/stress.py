"""Fee stress tests: strategies, wild markets, half-years, and the pool with the 15% one-sided limit."""
from model import *
import datetime as dt
TF,HF=.0005,.0010
def trade(s,T,h,L,side):
    p,t,lo,hi=D[s];i=np.searchsorted(t,T);j=np.minimum(np.maximum(i,np.searchsorted(t,T+h*3600)),len(p)-1)
    lg,sh=val(p,lo,hi,i,j,L);v=np.where(side==0,(lg+sh)/2,np.where(side>0,lg,sh))
    return np.maximum(0,np.minimum(v,CAP)-L*(TF+HF*h/24))-1-L*TF   # trader profit per $1 of margin
def past(s,T,h):
    p,t,*_=D[s];return p[np.maximum(0,np.searchsorted(t,T)-1)]/p[np.maximum(0,np.searchsorted(t,T-h*3600)-1)]-1
def vol(s,T,h=24):
    p,t,*_=D[s];return (np.searchsorted(t,T)-np.searchsorted(t,T-h*3600)).astype(float)
N=150000;L=20
S={'Both':lambda s,T:0*T,'Always long':lambda s,T:0*T+1,'Always short':lambda s,T:0*T-1,'Follow 24h trend':lambda s,T:np.sign(past(s,T,24)),'Fade 24h trend':lambda s,T:-np.sign(past(s,T,24)),'Follow 1h trend':lambda s,T:np.sign(past(s,T,1))}
print('Trader profit per $100 margin at 20x after fees (negative = pool earns)')
for n,f in S.items():
    for h in(4,24,168):
        o=[]
        for s in D:
            t=D[s][1];T=t[0]+8*86400+rng.random(N)*(t[-1]-t[0]-h*3600-8*86400);o.append(f'{s} {100*trade(s,T,h,L,f(s,T)).mean():+.1f}')
        print(f'{n:17}{h:4}h ',' '.join(o))
print('\nBoth, only opened when the last 24h was busiest 5%')
for h in(4,24,168):
    o=[]
    for s in D:
        t=D[s][1];T=t[0]+8*86400+rng.random(N)*(t[-1]-t[0]-h*3600-8*86400);v=vol(s,T);T=T[v>=np.quantile(v,.95)];o.append(f'{s} {100*trade(s,T,h,L,0*T).mean():+.1f}')
    print(f'{h}h',' '.join(o))
print('\nBoth 24h by half-year (trader profit per $100)')
for s in D:
    t=D[s][1];T=np.sort(t[0]+rng.random(N)*(t[-1]-t[0]-86400));r=trade(s,T,24,L,0*T);k=np.array([(dt.datetime.fromtimestamp(x,dt.timezone.utc).year*2+(dt.datetime.fromtimestamp(x,dt.timezone.utc).month>6)) for x in T[::50]]);r5=np.add.reduceat(r,np.arange(0,len(r),50))/50
    print(s,' '.join(f'{u//2}H{u%2+1} {100*r5[k==u].mean():+.1f}' for u in np.unique(k)))
print()
print('pool, $ reserved: one-sided crowds capped at 15% of pool, Both at 50%')
for n in S:
    U=.5 if n=='Both' else .15
    for lab,ss in(('4 markets 10mo',list(D)),('3 markets 2.5y',['BTC','ETH','OKB']),('OKB alone 2.5y',['OKB']),('BTC alone 2.5y',['BTC'])):
        a=max(D[s][1][0] for s in ss)+8*86400;T=np.arange(a,min(D[s][1][-1] for s in ss)-86400,6*3600.);c=pk=1.;dd=0
        for r in np.mean([trade(s,T,24,20,S[n](s,T)) for s in ss],0):
            c-=c*U/16*r;pk=max(pk,c);dd=max(dd,1-c/pk)
        print(f'{n:17}{lab:16} ended {"up" if c>1 else "DOWN"} {100*(c-1):+.0f}%  worst drop {100*dd:.0f}%')

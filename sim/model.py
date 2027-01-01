"""Value of a PerpX position from real price rounds. Mirrors PerpXEngine._value."""
import json,numpy as np
rng=np.random.default_rng(7)
def load(s):
    v=json.load(open(f'sim/data/{s}.json'));return np.array([x[1] for x in v]),np.array([x[2] for x in v],float)
def table(p,f):
    t=[p];k=1
    while 2*k<=len(p):t.append(f(t[-1][:-k],t[-1][k:]));k*=2
    return t
def rq(t,a,b,f):
    k=np.floor(np.log2(b-a+1)).astype(int);o=np.empty(len(a))
    for j in np.unique(k):
        m=k==j;o[m]=f(t[j][a[m]],t[j][b[m]-2**j+1])
    return o
def val(p,lo,hi,i,j,L):
    a=p[i];z=p[j];m=np.minimum(a,rq(lo,i,j,np.minimum));x=np.maximum(a,rq(hi,i,j,np.maximum))
    e=(m/a)**L;lg=e*(1+L*(z-m)/m);e=(a/x)**L;return lg,e*(1+L*(x-z)/x)

CAP=5
D={}
for s in['BTC','ETH','SOL','OKB']:
    p,t=load(s);D[s]=(p,t,table(p,np.minimum),table(p,np.maximum))

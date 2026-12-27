# fit.py: capacitance and resistance per micron of each layer, fitted to the extracted wires (SPEF) of the first routing pass
import sys,re,numpy as np
L={'met1':0,'met2':1,'met3':2,'met4':3,'met5':4}; V={'M1M2':0,'M2M3':1,'M3M4':2,'M4M5':3}
names={};cap={};res={}
cur=None;mode=0;keep=5
for l in open(sys.argv[2]):
    if l[0]=='*':
        if l.startswith('*D_NET'):
            _,k,c=l.split(); cur=k if int(k[1:])%keep==0 else None; mode=0
            if cur: cap[k]=float(c); res[k]=0.
        elif l.startswith('*RES'): mode=1
        elif l.startswith('*END'): mode=0
        elif l.startswith('*R_UNIT') or l.startswith('*C_UNIT'): print(l.strip())
        elif cur is None and l[1].isdigit():
            a=l.split()
            if len(a)==2: names[a[1].replace('\\','')]=a[0]
    elif mode==1 and cur: res[cur]+=float(l.split()[3])
rows={};k=None;on=False
pt=re.compile(r'\( (\S+) (\S+)')
for l in open(sys.argv[1]):
    if l.startswith('NETS'): on=True; continue
    if l.startswith('END NETS'): break
    if not on: continue
    s=l.split()
    if s and s[0]=='-':
        k=names.get(s[1].replace('\\','')); k=k if k in cap else None
        if k: rows[k]=[0.]*9
    if k and ('ROUTED' in l or 'NEW' in l):
        i=1+(s.index('ROUTED') if 'ROUTED' in s else s.index('NEW')); lay=s[i]
        p=pt.findall(l)
        if len(p)==2 and lay in L and 'RECT' not in l:
            (x,y),(X,Y)=p; x=int(x);y=int(y); X=x if X=='*' else int(X); Y=y if Y=='*' else int(Y)
            rows[k][L[lay]]+=(abs(X-x)+abs(Y-y))/1000.
        for v,j in V.items():
            if v in l: rows[k][5+j]+=1
ks=[k for k in rows if sum(rows[k][:5])>5]; A=np.array([rows[k] for k in ks]); c=np.array([cap[k] for k in ks]); r=np.array([res[k] for k in ks])
print('nets',len(ks),'um',A[:,:5].sum(0),'cap pF',c.sum(),'fF/um',1000*c.sum()/A[:,:5].sum())
x=np.linalg.lstsq(A[:,:5],c,rcond=None)[0]; print('cap pF/um',x,'sum ratio',(A[:,:5]@x).sum()/c.sum())
y=np.linalg.lstsq(A,r,rcond=None)[0]; print('res',y,'sum ratio',(A@y).sum()/r.sum())

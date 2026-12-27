# vpins.py <ant.rpt> <out>: one line "instance pin layer ratio limit" for each gate pin that breaks the antenna rule
import re,sys
net=pin=lay=None; v={}; prev=None
for l in open(sys.argv[1]):
    s=l.strip()
    if s.startswith('Net:'): net=s[4:].strip()
    elif s.startswith('Pin:'): pin=s[4:].split()[0]
    elif s.startswith('Layer:'): lay=s.split()[1]
    elif 'ratio:' in s and not s.startswith('Required'): prev=float(re.search(r'([\d.]+)$',s)[1])
    if 'VIOL' in s:
        lim=float(re.search(r'([\d.]+)',s)[1]); i,p=pin.rsplit('/',1)
        if (net,i,p) not in v: v[net,i,p]=(lay,prev,lim)
f=open(sys.argv[2],'w')
for (n,i,p),(l,a,b) in v.items(): f.write(f'{i} {p} {l} {a} {b}\n')
print('pins',len(v),'nets',len({k[0] for k in v}),'on diodes',sum(i.startswith('ANTENNA') for _,i,_ in v))

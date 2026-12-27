import re,collections,sys
r=sys.argv[1]
t=open(f'/root/asic/pl/{r}/cong1.rpt').read()
c=collections.Counter(); own=collections.Counter(); pos=collections.Counter()
for b in t.split('violation type:')[1:]:
    m=re.search(r'bbox = \(([\d.]+), ([\d.]+)\)',b); x,y=float(m[1]),float(m[2]); 
    pos[int(x//40)*40,int(y//40)*40]+=1
    c[re.search(r'capacity:(\d+)',b)[1],b.split()[0]]+=1
print(r,'capacity,dir',c.most_common(6)); print(pos.most_common(25))
# mirror to core frame
f=collections.Counter()
for (x,y),n in pos.items(): f[min(x,4260-x)//20*20,min(y,4260-y)//20*20]+=n
print('corner frame',f.most_common(25))

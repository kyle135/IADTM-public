import re,collections,sys
t=open(sys.argv[1]).read().split('violation type:')[1:]
c=collections.Counter(); z=0; N=collections.Counter()
for v in t:
    m=re.search(r'bbox = \(([\d.]+), ([\d.]+)\)',v); k=re.search(r'capacity:(\d+) usage:(\d+)',v)
    if int(k[1])<=1: z+=1; N.update(re.findall(r'net:(\S+)',v))
    c[(v.split()[0][0],int(float(m[1])//100)*100,int(float(m[2])//100)*100)]+=int(k[2])-int(k[1])
print(len(t),'cells with capacity 0/1:',z); print(c.most_common(30)); print(N.most_common(30))

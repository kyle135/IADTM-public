# ecoguide.py <guides in> <boxes.txt> <guides out>: adds the areas where eco2.tcl moved a gate's pins to its nets' guides
import sys,collections
add=collections.defaultdict(list)
for l in open(sys.argv[2]):
    n,b=l.rstrip('\n').split(' ',1); add[n].append(b)
f=open(sys.argv[1]);o=open(sys.argv[3],'w');cur=None;done=0
for l in f:
    s=l.strip()
    if s==')' and cur in add:
        for b in add[cur]:
            for m in ('met1','met2','met3'): o.write(b+' '+m+'\n')
        done+=1
    elif s not in('(',')') and ' ' not in s: cur=s
    o.write(l)
print('nets',len(add),'changed',done); assert done==len(add)

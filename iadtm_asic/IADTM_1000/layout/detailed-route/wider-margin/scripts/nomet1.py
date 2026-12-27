# nomet1.py <guides in> <pin boxes> <guides out>: for the nets in the pin boxes, moves guides on met1 up to met3, so that only
# the areas around the pins (added by ecoguide.py) allow met1, and a diode beside a gate sits on the wire that leaves the gate
import sys
nets={l.split(' ',1)[0] for l in open(sys.argv[2])}; o=open(sys.argv[3],'w'); cur=None; n=0
for l in open(sys.argv[1]):
    s=l.strip()
    if s not in('(',')') and ' ' not in s: cur=s
    elif cur in nets and s.endswith(' met1'): l=l.replace(' met1',' met3'); n+=1
    o.write(l)
print('nets',len(nets),'moved up',n)

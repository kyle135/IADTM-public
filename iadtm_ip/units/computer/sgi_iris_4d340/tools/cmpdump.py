#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Check an SGI PROM monitor `dump -w -x` capture against a PROM image.

usage: cmpdump.py <capture.txt> <prom.bin>
Expands SAME lines, reports mismatches in the image range and whether the image
repeats above it.
"""
import sys,re
cap,binp=sys.argv[1],sys.argv[2]
data=open(binp,'rb').read()
mem={}; last=None; same=False
lines=open(cap,errors='replace').read().splitlines()
rows=[]
for l in lines:
    m=re.match(r'0x([0-9a-f]{8}):\s+(.*)',l)
    if m:
        a=int(m.group(1),16); ws=[int(x,16) for x in m.group(2).split()]
        rows.append((a,ws))
    elif l.strip()=='SAME': rows.append(('SAME',None))
# expand SAME: repeat previous row until next row address
out={}
prev=None
for idx,(a,ws) in enumerate(rows):
    if a=='SAME':
        nxt=next((r[0] for r in rows[idx+1:] if r[0]!='SAME'),None)
        pa,pws=prev
        x=pa+16
        while nxt is not None and x<nxt:
            for k,w in enumerate(pws): out[x+4*k]=w
            x+=16
        continue
    for k,w in enumerate(ws): out[a+4*k]=w
    prev=(a,ws)
lo,hi=min(out),max(out)
print('dump range %08X-%08X words %d'%(lo,hi,len(out)))
mis=0
for a,w in out.items():
    off=a-0xBFC00000
    if off < len(data):
        if int.from_bytes(data[off:off+4],'big')!=w: mis+=1
print('mismatches within 128KB:',mis)
# aliasing above
for base in range(0xBFC20000,0xBFD00000,0x20000):
    eq=sum(1 for o in range(0,0x20000,4) if out.get(base+o)==int.from_bytes(data[o:o+4],'big'))
    print('%08X: %d/%d words equal to PROM'%(base,eq,0x8000), 'sample', ['%08x'%out.get(base+o,-1) for o in (0,4,8,12)])

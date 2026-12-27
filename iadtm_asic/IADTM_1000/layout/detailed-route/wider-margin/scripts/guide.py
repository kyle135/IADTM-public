# guide.py <in> <out> <net>...: drops the guides of nets the layout no longer has
import sys
gone=set(sys.argv[3:]); o=open(sys.argv[2],'w'); cur=None; n=0
for l in open(sys.argv[1]):
    s=l.strip()
    if s not in('(',')') and ' ' not in s: cur=s; n+=cur in gone
    if cur not in gone: o.write(l)
print('dropped',n); assert n==len(gone)

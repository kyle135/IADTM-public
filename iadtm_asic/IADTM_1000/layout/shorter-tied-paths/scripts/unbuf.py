# unbuf.py in.v out.v : removes the fan-out buffers that mapping added (buf_*, unnamed output net)
import re,sys,collections
t=open(sys.argv[1]).read()
al={}; kept=0
def r(m):
    global kept
    b=m[0]; a=re.search(r'\.A\((.*?)\)(?:,|\n)',b)[1]; x=re.search(r'\.X\((.*?)\)(?:,|\n)',b)[1]
    if re.fullmatch(r'_\d+_',x): al[x]=a; return ''
    kept+=1; return b
t=re.sub(r'  sky130_fd_sc_hd__buf_\d+ \S+ \(\n.*?\n  \);\n',r,t,flags=re.S)
def root(n):
    while n in al: n=al[n]
    return n
w=t.count('\n')
t=re.sub(r'  wire (_\d+_);\n',lambda m:'' if m[1] in al else m[0],t)
t=re.sub(r'(?<![\w.\\\[])_\d+_(?!\w)',lambda m:root(m[0]),t)
open(sys.argv[2],'w').write(t); print('removed',len(al),'kept',kept,'assigns',len(re.findall(r'^  assign ',t,re.M)))

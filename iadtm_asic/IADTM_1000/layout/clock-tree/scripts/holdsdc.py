# holdsdc.py in out : drop the corner tags; a two-clock setup path is checked for hold at the same edge
import re,sys
s=re.sub(r' -corner [a-z]*','',open(sys.argv[1]).read())
m=list(re.finditer(r'set_multicycle_path -setup\\\n.*?\]\]( 2| 1)\n',s,re.S)); assert len(m)==2,len(m)
open(sys.argv[2],'w').write(s+"\n"+''.join(x.group(0).replace('-setup','-hold')[:-3]+(' 1\n' if x.group(1)==' 2' else ' 0\n') for x in m))

cd /root/asic/pl; O=/root/asic/nix-openroad/bin/openroad
/root/asic/bin/timenl2.sh /root/asic/pl/r9/flat.v new7 > r9/time.log 2>&1; echo TIMED
NETLIST=r9/net.v OUT=chk9 ONLY=1 FIRST=mapped $O -exit -no_splash pl2.tcl > r9/chk.log 2>&1; echo CHECKED
NETLIST=/root/asic/pl/r9/net_nb.v OUT=r9 FIRST=unbuffered DENSITY=0.55 $O -exit -no_splash pl2.tcl > r9/log 2>&1; echo PLACED
OUT=r9 $O -exit -no_splash post.tcl > r9/post.log 2>&1; echo ROUTED

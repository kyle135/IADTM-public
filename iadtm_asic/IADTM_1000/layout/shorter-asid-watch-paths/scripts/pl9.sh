while ! grep -q SYNTHDONE /root/asic/log/new8; do sleep 10; done
cd /root/asic/pl; N=$(find /root/asic/new8 -name "asic_top.nl.v" | head -1); echo "netlist $N modules $(grep -c '^module ' $N)"
./prep.sh $N r10 || exit 1
cd /root/asic/pl; O=/root/asic/nix-openroad/bin/openroad
/root/asic/bin/timenl2.sh /root/asic/pl/r10/flat.v new8 > r10/time.log 2>&1; echo TIMED
NETLIST=r10/net.v OUT=chk10 ONLY=1 FIRST=mapped $O -exit -no_splash pl2.tcl > r10/chk.log 2>&1; echo CHECKED
NETLIST=/root/asic/pl/r10/net_nb.v OUT=r10 FIRST=unbuffered DENSITY=0.55 $O -exit -no_splash pl2.tcl > r10/log 2>&1; echo PLACED
OUT=r10 $O -exit -no_splash post.tcl > r10/post.log 2>&1; echo ROUTED

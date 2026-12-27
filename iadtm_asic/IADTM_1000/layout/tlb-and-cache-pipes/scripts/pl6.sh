while ! grep -q SYNTHDONE /root/asic/log/new6; do sleep 10; done
cd /root/asic/pl; N=$(find /root/asic/new6 -name "asic_top.nl.v" | head -1); echo "netlist $N modules $(grep -c '^module ' $N)"
./prep.sh $N r8 || exit 1
/root/asic/bin/timenl.sh /root/asic/pl/r8/flat.v new6 > r8/time.log 2>&1; echo TIMED
O=/root/asic/nix-openroad/bin/openroad
NETLIST=r8/net.v OUT=chk8 ONLY=1 FIRST=mapped $O -exit -no_splash pl.tcl > r8/chk.log 2>&1; echo CHECKED
NETLIST=/root/asic/pl/r8/net_nb.v OUT=r8 FIRST=unbuffered DENSITY=0.55 $O -exit -no_splash pl.tcl > r8/log 2>&1; echo PLACED
OUT=r8 $O -exit -no_splash post.tcl > r8/post.log 2>&1; echo ROUTED

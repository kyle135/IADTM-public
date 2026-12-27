# third layout with antenna diodes: detailed route from pass 14's wires, extraction, antennas and timing
cd /root/asic/pl; O=/root/asic/nix-openroad/bin/openroad; I=${1:-30}
r() { echo "$1 $? $(date -u +%T)"; }
[ -f d12/drt_$I.odb ] || { GUIDE=e3/route.guide IN=e3/ad.odb OUT=d12 ITER=$I $O -exit -no_splash drt.tcl > d12/log 2>&1; r ROUTE; }
[ -f d12/drt_$I.odb ] || exit
for c in nom max min; do IN=d12/drt_$I.odb C=$c OUT=x12/w_$c.spef $O -exit -no_splash rcx.tcl > x12/rcx_$c.log 2>&1 & done; wait; r RCX
IN=d12/drt_$I.odb $O -exit -no_splash ant.tcl > x12/ant.log 2>&1 &
IN=d12/drt_$I.odb SDC=v10/cts.sdc SPEF=x12/w_nom.spef $O -exit -no_splash quick.tcl > x12/quick.log 2>&1; r QUICK
IN=d12/drt_$I.odb SDC=v10/cts.sdc SPEF=x12/w OUT=x12 $O -exit -no_splash post5.tcl > x12/post.log 2>&1; r POST; wait; echo ALLDONE

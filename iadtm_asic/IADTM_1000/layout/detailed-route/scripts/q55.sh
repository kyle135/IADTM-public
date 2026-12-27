# third layout with antenna diodes: detailed route from pass 14's wires, extraction, antennas and timing
cd /root/asic/pl; O=/root/asic/nix-openroad/bin/openroad; I=${1:-30}
r() { echo "$1 $? $(date -u +%T)"; }
[ -f d11/drt_$I.odb ] || { GUIDE=e2/route.guide IN=e2/eco.odb OUT=d11 ITER=$I $O -exit -no_splash drt.tcl > d11/log 2>&1; r ROUTE; }
[ -f d11/drt_$I.odb ] || exit
for c in nom max min; do IN=d11/drt_$I.odb C=$c OUT=x11/w_$c.spef $O -exit -no_splash rcx.tcl > x11/rcx_$c.log 2>&1 & done; wait; r RCX
IN=d11/drt_$I.odb $O -exit -no_splash ant.tcl > x11/ant.log 2>&1 &
IN=d11/drt_$I.odb SDC=v10/cts.sdc SPEF=x11/w_nom.spef $O -exit -no_splash quick.tcl > x11/quick.log 2>&1; r QUICK
IN=d11/drt_$I.odb SDC=v10/cts.sdc SPEF=x11/w OUT=x11 $O -exit -no_splash post5.tcl > x11/post.log 2>&1; r POST; wait; echo ALLDONE

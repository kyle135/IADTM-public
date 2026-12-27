# third layout, second half: detailed route of the layout with the enlarged gates, extraction and timing
cd /root/asic/pl; O=/root/asic/nix-openroad/bin/openroad
r() { echo "$1 $? $(date -u +%T)"; }
[ -f d9/drt_14.odb ] || { GUIDE=e1/route.guide IN=e1/eco.odb OUT=d9 ITER=14 $O -exit -no_splash drt.tcl > d9/log 2>&1; r STAGE14; }
[ -f d9/drt_14.odb ] || exit
for c in nom max min; do IN=d9/drt_14.odb C=$c OUT=x9/w_$c.spef $O -exit -no_splash rcx.tcl > x9/rcx_$c.log 2>&1 & done; wait; r RCX
IN=d9/drt_14.odb $O -exit -no_splash ant.tcl > x9/ant.log 2>&1 &
IN=d9/drt_14.odb SDC=v10/cts.sdc SPEF=x9/w_nom.spef $O -exit -no_splash quick.tcl > x9/quick.log 2>&1; r QUICK
IN=d9/drt_14.odb SDC=v10/cts.sdc SPEF=x9/w OUT=x9 $O -exit -no_splash post5.tcl > x9/post.log 2>&1; r POST; wait; echo ALLDONE

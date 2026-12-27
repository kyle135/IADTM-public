# third layout: relays, clock tree, resets, repair, global and detailed route, extraction and timing
cd /root/asic/pl; O=/root/asic/nix-openroad/bin/openroad
r() { echo "$1 $? $(date -u +%T)"; }
if [ ! -f xw/placed.odb ]; then
IN=r36/gpl.odb SDC=r32/fp.sdc OUT=r40 $O -exit -no_splash pl8.tcl > r40/log 2>&1; r PLACED; [ -f r40/rd.odb ] || exit
IN=r40/rd.odb SDC=r32/fph.sdc OUT=v10 CTSARGS="-sink_clustering_enable -sink_clustering_size 50 -sink_clustering_max_diameter 100 -no_insertion_delay" $O -exit -no_splash cts6.tcl > v10/log 2>&1; r CTS; [ -f v10/cts.odb ] || exit
IN=v10/cts.odb $O -exit -no_splash grid.tcl > v10/grid.log 2>&1 &
sed '/set_case_analysis/d' v10/cts.sdc > r41/rst.sdc
IN=v10/cts.odb SDC=r41/rst.sdc OUT=r41 $O -exit -no_splash rst6.tcl > r41/log 2>&1; r RESETS; [ -f r41/pr.odb ] || exit
PLACE=1 IN=r41/pr.odb SDC=v10/cts.sdc OUT=xw $O -exit -no_splash flow10.tcl > xw/log2 2>&1; r FLOW; [ -f xw/placed.odb ] || exit
fi
[ -f /tmp/hold50 ] && exit
[ -f d8/drt_0.odb ] || { FIRST=1 GUIDE=xw/route.guide IN=xw/placed.odb OUT=d8 ITER=0 $O -exit -no_splash drt.tcl > d8/log 2>&1; cp d8/log d8/log_0; r STAGE0; }
[ -f d8/drt_14.odb ] || { IN=d8/drt_0.odb OUT=d8 ITER=14 $O -exit -no_splash drt.tcl > d8/log 2>&1; r STAGE14; }
[ -f d8/drt_14.odb ] || exit
for c in nom max min; do IN=d8/drt_14.odb C=$c OUT=x9/w_$c.spef $O -exit -no_splash rcx.tcl > x9/rcx_$c.log 2>&1 & done; wait; r RCX
IN=d8/drt_14.odb $O -exit -no_splash ant.tcl > x9/ant.log 2>&1 &
IN=d8/drt_14.odb SDC=v10/cts.sdc SPEF=x9/w_nom.spef $O -exit -no_splash quick.tcl > x9/quick.log 2>&1; r QUICK
IN=d8/drt_14.odb SDC=v10/cts.sdc SPEF=x9/w OUT=x9 $O -exit -no_splash post5.tcl > x9/post.log 2>&1; r POST; wait; echo ALLDONE

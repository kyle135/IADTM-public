cd /root/asic/pl; O=/root/asic/nix-openroad/bin/openroad
r() { echo "$1 $? $(date -u +%T)"; }
IN=r36/gpl.odb SDC=r32/fp.sdc OUT=r38 $O -exit -no_splash pl7.tcl > r38/log 2>&1; r PLACED
[ -f r38/rd.odb ] || exit
IN=r38/rd.odb SDC=r32/fph.sdc OUT=v8 CTSARGS="-sink_clustering_enable -sink_clustering_size 50 -sink_clustering_max_diameter 100 -no_insertion_delay" $O -exit -no_splash cts6.tcl > v8/log 2>&1; r CTS
[ -f v8/cts.odb ] || exit
IN=v8/cts.odb $O -exit -no_splash grid.tcl > v8/grid.log 2>&1 &
sed '/set_case_analysis/d' v8/cts.sdc > r39/rst.sdc
IN=v8/cts.odb SDC=r39/rst.sdc OUT=r39 $O -exit -no_splash rst6.tcl > r39/log 2>&1; r RESETS
[ -f r39/pr.odb ] || exit
PLACE=1 IN=r39/pr.odb SDC=v8/cts.sdc OUT=xu $O -exit -no_splash flow9.tcl > xu/log2 2>&1; r FLOW

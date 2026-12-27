cd /root/asic/pl; O=/root/asic/nix-openroad/bin/openroad
[ -f r36/rd.odb ] || IN=r32/fp.odb SDC=r32/fp.sdc OUT=r36 VW=1.6 HW=8 DENSITY=0.55 $O -exit -no_splash pl6.tcl > r36/log 2>&1; echo "PLACED $? $(date -u +%T)"
[ -f v6/cts.odb ] || IN=r36/rd.odb SDC=r32/fph.sdc OUT=v6 CTSARGS="-sink_clustering_enable -sink_clustering_size 50 -sink_clustering_max_diameter 100 -no_insertion_delay" $O -exit -no_splash cts6.tcl > v6/log 2>&1; echo "CTS $? $(date -u +%T)"

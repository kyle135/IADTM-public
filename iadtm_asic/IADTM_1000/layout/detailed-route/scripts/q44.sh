cd /root/asic/pl; O=/root/asic/nix-openroad/bin/openroad
while [ ! -f d7/drt_0.odb ]; do sleep 3; done
IN=d7/drt_0.odb C=nom OUT=x7/w_nom.spef $O -exit -no_splash rcx.tcl > x7/rcx.log 2>&1
IN=d7/drt_0.odb SDC=v8/cts.sdc SPEF=x7/w_nom.spef $O -exit -no_splash quick.tcl > x7/quick.log 2>&1; echo "QUICK $? $(date -u +%T)"

cd /root/asic/pl; O=/root/asic/nix-openroad/bin/openroad
for c in max min; do IN=d7/drt_0.odb C=$c OUT=x7/w_$c.spef $O -exit -no_splash rcx.tcl > x7/rcx_$c.log 2>&1; done
IN=d7/drt_0.odb SDC=v8/cts.sdc SPEF=x7/w OUT=x7 $O -exit -no_splash post5.tcl > x7/post.log 2>&1; echo POST7 $?

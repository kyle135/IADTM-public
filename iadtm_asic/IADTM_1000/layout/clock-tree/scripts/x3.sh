cd /root/asic/pl; SDC=vc/cts.sdc IN=x2/placed.odb OUT=x3 /root/asic/nix-openroad/bin/openroad -exit -no_splash flow5.tcl > x3/log2 2>&1; echo FLOW $?

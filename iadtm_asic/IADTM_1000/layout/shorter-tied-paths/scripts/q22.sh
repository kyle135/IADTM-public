while ! grep -q SYNTHDONE /root/asic/log/new10; do sleep 5; done
cd /root/asic/pl; O=/root/asic/nix-openroad/bin/openroad
./prep.sh /root/asic/new10/iadtm_asic/IADTM_1000/runs/asic_top_native/02-yosys-synthesis/asic_top.nl.v r22; echo PREP $?
/root/asic/bin/timenl2.sh /root/asic/pl/r22/flat.v new10; echo TIMED
NETLIST=/root/asic/pl/r22/net_nb.v OUT=r22 FIRST=unbuffered DENSITY=0.55 GPARGS="" $O -exit -no_splash pl3h.tcl > r22/log 2>&1; echo PLACED $?
sed 's/ -corner [a-z]*//g' r22/fp.sdc > r22/fp1.sdc
IN=r22/rd.odb PLACE=1 OUT=r22 $O -exit -no_splash flow2c.tcl > r22/log2 2>&1; echo FLOW2 $?

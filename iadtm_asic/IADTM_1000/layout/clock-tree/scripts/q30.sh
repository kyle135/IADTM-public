while ! grep -q SYNTHDONE /root/asic/log/new11; do sleep 5; done
cd /root/asic/pl; O=/root/asic/nix-openroad/bin/openroad
./prep.sh /root/asic/new11/iadtm_asic/IADTM_1000/runs/asic_top_native/02-yosys-synthesis/asic_top.nl.v r30; echo PREP $?
/root/asic/bin/timenl2.sh /root/asic/pl/r30/flat.v new11; echo TIMED
NETLIST=/root/asic/pl/r30/net_nb.v OUT=r30 FIRST=unbuffered DENSITY=0.55 GPARGS="" $O -exit -no_splash pl3h.tcl > r30/log 2>&1; echo PLACED $?
python3 -I /tmp/holdsdc.py r30/fp.sdc r30/fph.sdc; mkdir -p vc
CTSARGS="-sink_clustering_enable -sink_clustering_size 50 -sink_clustering_max_diameter 100 -no_insertion_delay" IN=r30/rd.odb SDC=r30/fph.sdc OUT=vc $O -exit -no_splash ctsv.tcl > vc/log 2>&1; echo CTS $?
bash /tmp/qx.sh vc 2

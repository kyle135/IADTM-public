while ! grep -q SYNTHDONE /root/asic/log/new13; do sleep 5; done
cd /root/asic/pl; O=/root/asic/nix-openroad/bin/openroad; N=/root/asic/new13/iadtm_asic/IADTM_1000/runs/asic_top_native/02-yosys-synthesis/asic_top.nl.v
./prep.sh $N r32; echo PREP $?
/root/asic/bin/timenl2.sh /root/asic/pl/r32/flat.v new13; echo TIMED
NETLIST=/root/asic/pl/r32/net_nb.v OUT=r32 FIRST=unbuffered DENSITY=0.55 GPARGS="" $O -exit -no_splash pl3h.tcl > r32/log 2>&1; echo PLACED $?
python3 -I /tmp/holdsdc.py r32/fp.sdc r32/fph.sdc; mkdir -p ve
CTSARGS="-sink_clustering_enable -sink_clustering_size 50 -sink_clustering_max_diameter 100 -no_insertion_delay" IN=r32/rd.odb SDC=r32/fph.sdc OUT=ve $O -exit -no_splash ctsv.tcl > ve/log 2>&1; echo CTS $?
bash /tmp/qx5.sh ve 5

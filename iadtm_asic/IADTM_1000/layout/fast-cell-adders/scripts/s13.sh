export EXTRA="'SYNTH_KEEP_HIERARCHY_MODULES=[\"alu_fast_add*\"]' 'EXTRA_EXCLUDED_CELLS=[\"sky130_fd_sc_hd__or3*\",\"sky130_fd_sc_hd__or4*\"]'"
/root/asic/bin/synth.sh /root/asic/new13 > /root/asic/log/new13 2>&1

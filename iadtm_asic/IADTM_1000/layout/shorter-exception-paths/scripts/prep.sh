#!/bin/bash
# prep.sh netlist.v outdir : one flat module, without the DDR2 and PCIe black boxes or mapping's fan-out buffers
set -e; mkdir -p $2; H=/root/asic/pdk/share/pdk/sky130A/libs.ref/sky130_fd_sc_hd
/root/asic/nix-yosys/bin/yosys -q -p "read_verilog $1; setattr -mod -unset keep_hierarchy *; hierarchy -top asic_top; flatten; opt_clean -purge; write_verilog -noattr -noexpr -nodec $2/flat.v"
python3 -I - $2 <<'P'
import re,sys
d=sys.argv[1]; t=open(d+'/flat.v').read()
t,n=re.subn(r'\n  \\?(?:ddr2_controller|pcie_endpoint)\S* .*?\n  \);',"",t,flags=re.S); print('black boxes removed',n,'modules',len(re.findall(r'^module ',t,re.M)))
open(d+'/net.v','w').write(t)
P
python3 -I /root/asic/pl/unbuf.py $2/net.v $2/net_nb.v

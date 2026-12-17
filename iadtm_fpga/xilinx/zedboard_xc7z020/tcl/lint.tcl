# Author: Kyle D. Gilsdorf
# RTL elaboration only (no XDC, no netlist): catches syntax, width and hierarchy
# errors in the Vivado front end. Run from build/ by "make verilog".
#   vivado -mode batch -source lint.tcl -tclargs <sources.tcl> <top> <part>
set sources_file [lindex $argv 0]
set top          [lindex $argv 1]
set part         [lindex $argv 2]

source $sources_file
read_verilog -sv $SOURCES
synth_design -top $top -part $part -verilog_define XILINX_VIVADO -rtl

set sources_file [lindex $argv 0]
set top          [lindex $argv 1]
set part         [lindex $argv 2]

source $sources_file
read_verilog -sv $SOURCES
synth_design -top $top -part $part -verilog_define XILINX_VIVADO -rtl

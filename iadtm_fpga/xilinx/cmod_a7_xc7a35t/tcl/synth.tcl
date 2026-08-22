set sources_file [lindex $argv 0]
set xdc_file     [lindex $argv 1]
set part         [lindex $argv 2]
set top          [lindex $argv 3]

source $sources_file
read_verilog -sv $SOURCES
read_xdc $xdc_file
synth_design -top $top -part $part -verilog_define XILINX_VIVADO
write_checkpoint -force build/post_synth.dcp
report_utilization -file build/post_synth_util.rpt

# Author: Kyle D. Gilsdorf
# Generate the DDR3 controller (module ddr3_mig, Vivado's 7-series Memory Interface
# Generator, mig_7series) from mig/ddr3_mig.prj into build/ddr3/ip. Sourced by synth.tcl and
# lint.tcl, inside an in-memory project. The controller is AMD's: nothing it generates goes
# in the repository.
#   ddr3_mig_generate <prj> <ip dir>
proc ddr3_mig_generate {prj ip_dir} {
    file delete -force $ip_dir
    file mkdir $ip_dir
    create_ip -name mig_7series -vendor xilinx.com -library ip -module_name ddr3_mig -dir $ip_dir
    # The generator takes the .prj by a name relative to the IP's own directory
    file copy -force $prj [file join $ip_dir ddr3_mig ddr3_mig.prj]
    set_property -dict [list \
        CONFIG.XML_INPUT_FILE        {ddr3_mig.prj} \
        CONFIG.RESET_BOARD_INTERFACE {Custom} \
        CONFIG.MIG_DONT_TOUCH_PARAM  {Custom} \
        CONFIG.BOARD_MIG_PARAM       {Custom}] [get_ips ddr3_mig]
    generate_target all [get_ips ddr3_mig]
}

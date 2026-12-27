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
    file mkdir [file join $ip_dir ddr3_mig]
    set in  [open $prj]
    set txt [read $in]
    close $in
    # The .prj names the XC7K325T; a trial build (make TRIAL=1) has another part, whose name
    # the generator writes as xc7k160t-ffg676/-1
    if {![regexp {^(xc7k\d+t)(ffg676)-(\d)$} [get_property PART [current_project]] -> dev pkg speed]} {
        error "IADTM: [get_property PART [current_project]] is not a Kintex-7 in the FFG676 package"
    }
    regsub {<TargetFPGA>[^<]*</TargetFPGA>} $txt "<TargetFPGA>$dev-$pkg/-$speed</TargetFPGA>" txt
    set out [open [file join $ip_dir ddr3_mig ddr3_mig.prj] w]
    puts -nonewline $out $txt
    close $out
    set_property -dict [list \
        CONFIG.XML_INPUT_FILE        {ddr3_mig.prj} \
        CONFIG.RESET_BOARD_INTERFACE {Custom} \
        CONFIG.MIG_DONT_TOUCH_PARAM  {Custom} \
        CONFIG.BOARD_MIG_PARAM       {Custom}] [get_ips ddr3_mig]
    generate_target all [get_ips ddr3_mig]
}

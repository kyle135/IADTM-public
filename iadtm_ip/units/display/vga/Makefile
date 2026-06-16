SHELL                   := /bin/bash
THIS_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY      := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../..)
IP_NAME    := display
UNIT_NAME  := vga

#------------------------------------------------------------------------------------------
# Design units
#------------------------------------------------------------------------------------------
# Only vga_syn_counters has a self-checking TB (vga_syn_counters_tb).
# vga_controller and vga_pixel_ram are pulled in for synthesis coverage but
# remain unverified at the unit level.
TOP_NAME   := vga_syn_counters
ORFS_TOP   := $(TOP_NAME)

# Timing constraints for Static Timing Analysis (STA)
# VGA controller uses 25.175 MHz pixel clock for 640×480@60Hz
# Clock period = 1/25.175MHz ≈ 39.721 ns
STA_CLOCK_PORT        := i_clk
STA_CLOCK_PERIOD      := 39.721

include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/$(UNIT_NAME)/inc/$(UNIT_NAME)_filelist.mk)
TOPS              := $(TOP_NAME)
VERILOG_INCLUDE   := $(sort $(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(sort $(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES := $(sort $(ALL_VERILOG_HVL_FILES))

#------------------------------------------------------------------------------------------
# Clean target
#------------------------------------------------------------------------------------------
clean:
	-rm -f $(TOP_NAME)_tb
	-rm -f *.vcd *.vvp *.vcd.fst *.jou *.log *.pb *.wdb
	-rm -rf xsim.dir
	-rm -f *.timestamp
	-rm -f *_orfs_netlist.v *_orfs.json *_orfs_synth.log
	-rm -f *_sta.sdc *_sta_openroad.tcl *_sta_opensta.tcl
	-rm -f *_sta_openroad.log *_sta_opensta.log

#------------------------------------------------------------------------------------------
# Simulation targets
#------------------------------------------------------------------------------------------
iverilog_all: .iverilog.simulate.timestamp
xilinx_all:   .xilinx.simulate.timestamp
questa_all:   .questa.simulate.timestamp

#------------------------------------------------------------------------------------------
# Synthesis and STA targets
#------------------------------------------------------------------------------------------
# orfs_synth:   Generate synthesized netlist with Yosys (ORFS flow)
# sta_openroad: Post-synthesis timing analysis with OpenROAD
# sta_opensta:  Post-synthesis timing analysis with OpenSTA
# sta:          Alias for sta_opensta (default STA flow)
#------------------------------------------------------------------------------------------
orfs_synth: .orfs.synth.timestamp
sta_openroad: .sta_openroad.report.timestamp
sta_opensta: .sta_opensta.report.timestamp
sta: sta_opensta

# Placeholder targets for STA report generation
.sta_openroad.report.timestamp: sta_openroad
	@touch $@

.sta_opensta.report.timestamp: sta_opensta
	@touch $@

.PHONY: clean iverilog_all xilinx_all questa_all orfs_synth sta_openroad sta_opensta sta

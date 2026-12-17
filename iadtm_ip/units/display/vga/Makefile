# Author: Kyle D. Gilsdorf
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
LIBRELANE_TOP   := $(TOP_NAME)

# Timing constraints for Static Timing Analysis (STA)
# VGA controller uses 25.175 MHz pixel clock for 640×480@60Hz
# Clock period = 1/25.175MHz ≈ 39.721 ns
LIBRELANE_CLOCK_PORT        := i_clk
LIBRELANE_CLOCK_PERIOD      := 39.721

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
	-rm -rf obj_dir_*
	-rm -f $(TOP_NAME)_tb
	-rm -f *.vcd *.vcd.fst *.jou *.log *.pb *.wdb
	-rm -rf xsim.dir
	-rm -f *.timestamp

#------------------------------------------------------------------------------------------
# Simulation targets
#------------------------------------------------------------------------------------------
verilator_all: .verilator.simulate.timestamp
xilinx_all:   .xilinx.simulate.timestamp
questa_all:   .questa.simulate.timestamp

.PHONY: clean verilator_all xilinx_all questa_all

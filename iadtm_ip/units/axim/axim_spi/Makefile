# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Ingredients
#----------------------------------------------------------------------------------------
# Define System Variables
SHELL                   := /bin/bash
WHOAMI                  := $(shell whoami)
HOST_TYPE               := $(shell arch)
#----------------------------------------------------------------------------------------
# Find our top-level paths
THIS_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY      := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../..)
#----------------------------------------------------------------------------------------
# Design variables
IP_NAME    := axim
UNIT_NAME  := axim_spi
TOP_NAME   := axim_spi
#----------------------------------------------------------------------------------------
# Unit-specific overrides for shared tools.mk recipes (must precede the include
# so rule prereqs pick them up at read time).
#----------------------------------------------------------------------------------------
# Yosys generic-synth needs the master submodule alongside the top wrapper.
SYN_SRC_SV_DEPS := $(THIS_MAKEFILE_DIRECTORY)hdl/spi_master.sv
# Constraints for the place-and-route targets (make xilinx_impl / ice40_impl)
XILINX_IMPL_XDC := $(THIS_MAKEFILE_DIRECTORY)syn/axim_spi.xdc
ICE40_IMPL_PCF  := $(THIS_MAKEFILE_DIRECTORY)syn/axim_spi.pcf
# The top has 154 ports and the default xc7a35tcpg236 package 106 user I/O, so
# place and route uses the same die in the 324-ball package (210 user I/O).
XILINX_IMPL_PART := xc7a35tcsg324-1
#----------------------------------------------------------------------------------------
# Include dependencies
# Mapped for area this unit is smaller and also faster at the slow corner than with the default
# DELAY 1 (HW-041). \u0020 is a JSON space, as Make splits this list at spaces.
LIBRELANE_CONFIG_OVERRIDES := 'SYNTH_STRATEGY="AREA\u00200"'
include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/$(UNIT_NAME)/inc/axim_spi_filelist.mk)
#----------------------------------------------------------------------------------------
# HDL/HVL ingredients
#----------------------------------------------------------------------------------------
TOPS              := $(TOP_NAME)
VERILOG_INCLUDE   := $(sort $(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(sort $(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES := $(sort $(ALL_VERILOG_HVL_FILES))
#----------------------------------------------------------------------------------------
# Test Parameters
#----------------------------------------------------------------------------------------
# Recipes
#----------------------------------------------------------------------------------------
# Clean
clean:
	-rm -rf obj_dir_*
	-rm -f $(TOP_NAME)_tb
	-rm -f *.vcd
	-rm -f *.vcd.fst
	-rm -f *.jou
	-rm -f *.log
	-rm -f *.pb
	-rm -f *.wdb
	-rm -rf xsim.dir
	-rm -f *.timestamp

# Simulate
verilator_all: .verilator.simulate.timestamp
xilinx_all:   .xilinx.simulate.timestamp
questa_all:   .questa.simulate.timestamp

.PHONY: clean verilator_all xilinx_all questa_all

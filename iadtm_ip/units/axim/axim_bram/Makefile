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
UNIT_NAME  := axim_bram
TOP_NAME   := axim_bram
#----------------------------------------------------------------------------------------
# Unit-specific overrides for shared tools.mk recipes (must precede the include
# so rule prereqs pick them up at read time).
#----------------------------------------------------------------------------------------
# Yosys generic-synth needs the shared simple_dual_port_memory SV alongside
# the unit's own top SV (tools.mk pulls $(SYN_SRC_SV_TOP) by default).
SYN_SRC_SV_DEPS := $(abspath $(IADTM_IP_DIRECTORY)/units/memory/simple_dual_port_memory/hdl/simple_dual_port_memory.sv)
# Memory window unit: peakrdl-regblock has nothing to generate, so drop it
# from rdl-all (and don't invoke rdl-regblock directly).
RDL_REGBLOCK_ENABLE := 0
# Constraints for the vendor place-and-route targets (make xilinx_impl / altera_impl)
XILINX_IMPL_XDC := $(THIS_MAKEFILE_DIRECTORY)syn/axim_bram.xdc
ALTERA_IMPL_SDC := $(THIS_MAKEFILE_DIRECTORY)syn/axim_bram.sdc
# The top has 148 ports and the default xc7a35tcpg236 package 106 user I/O, so
# place and route uses the same die in the 324-ball package (210 user I/O).
XILINX_IMPL_PART := xc7a35tcsg324-1
# Keep the SDPRAM as a $mem_v2 cell during legacy synthesis instead of letting
# `synth -flatten` explode every bit into a discrete FF. Without this, the
# §9.3 table reports ~131k flip-flops that are really the storage array.
#----------------------------------------------------------------------------------------
# Include dependencies
include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/$(UNIT_NAME)/inc/$(UNIT_NAME)_filelist.mk)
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

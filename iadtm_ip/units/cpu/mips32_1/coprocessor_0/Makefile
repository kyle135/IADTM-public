# Author: Kyle D. Gilsdorf
#------------------------------------------------------------------------------
# Ingredients
#------------------------------------------------------------------------------
# Define System Variables
SHELL := /bin/bash
WHOAMI := $(shell whoami)
HOST_TYPE := $(shell arch)
#----------------------------------------------------------------------------------------
# Find our top-level paths
THIS_MAKEFILE := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../../..)
#----------------------------------------------------------------------------------------
# Design variables
IP_NAME := cpu
UNIT_NAME := mips32_1
TOP_NAME := coprocessor_0
FPGA_SYNTH_TOP := $(TOP_NAME)
#----------------------------------------------------------------------------------------
# Include dependencies
include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/$(UNIT_NAME)/$(TOP_NAME)/inc/$(TOP_NAME)_filelist.mk)
#----------------------------------------------------------------------------------------
# HDL/HVL ingredients
TOPS := $(sort $(COPROCESSOR_0_TOPS))
C_INCLUDE := $(call uniq, $(ALL_C_INCLUDE))
C_FILES := $(call uniq, $(ALL_C_FILES))
VERILOG_INCLUDE := $(call uniq, $(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(call uniq, $(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES := $(call uniq, $(ALL_VERILOG_HVL_FILES))

#----------------------------------------------------------------------------------------
# Recipes
#----------------------------------------------------------------------------------------
# Clean
clean:
	-rm -f .*.timestamp
	-rm -rf work
	-rm -f $(TOP_NAME)_tb
	-rm -f *.vcd
	-rm -f *.vcd.fst
	-rm -f *.jou
	-rm -f *.log
	-rm -f *.pb
	-rm -f *.wdb
	-rm -rf xsim.dir
	-rm -f *.so
	-rm -f transcript

# Simulate
xilinx_all: .xilinx.simulate.timestamp
questa_all: .questa.simulate.timestamp
verilator_interrupt_all: ; $(VERILATOR) --binary --timing --top-module coprocessor_0_interrupt_tb -Wall -Wno-fatal -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM hdl/coprocessor_0_hdl_pkg.sv hdl/coprocessor_0.sv hvl/coprocessor_0_interrupt_tb.sv -Mdir obj_dir_interrupt && ./obj_dir_interrupt/Vcoprocessor_0_interrupt_tb

# Synthesize
.PHONY: clean xilinx_all verilator_interrupt_all synthesize_design

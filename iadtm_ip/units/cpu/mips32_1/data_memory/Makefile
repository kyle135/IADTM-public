#------------------------------------------------------------------------------
# Licensing:    Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
#               SPDX-License-Identifier: CERN-OHL-P-2.0
# Company:      It's All Digital To Me
# Author:       Kyle D. Gilsdorf
# Description:  Makefile for data_memory UVM verification
#------------------------------------------------------------------------------
# Define System Variables
SHELL := /bin/bash
WHOAMI := $(shell whoami)
HOST_TYPE := $(shell arch)
#------------------------------------------------------------------------------
# Find our top-level paths
THIS_MAKEFILE := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../../..)
#------------------------------------------------------------------------------
# Design variables
IP_NAME := cpu
UNIT_NAME := mips32_1
TOP_NAME := data_memory
FPGA_SYNTH_TOP := $(TOP_NAME)
#------------------------------------------------------------------------------
# Include dependencies
include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/$(UNIT_NAME)/$(TOP_NAME)/inc/$(TOP_NAME)_filelist.mk)
#------------------------------------------------------------------------------
# HDL/HVL ingredients
TOPS := $(sort $(DATAMEMORY_TOPS))
C_INCLUDE := $(call uniq, $(ALL_C_INCLUDE))
C_FILES := $(call uniq, $(ALL_C_FILES))
VERILOG_INCLUDE := $(call uniq, $(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(call uniq, $(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES := $(call uniq, $(ALL_VERILOG_HVL_FILES))

#------------------------------------------------------------------------------
# Recipes
#------------------------------------------------------------------------------
# Clean
clean:
	-rm -f .*.timestamp
	-rm -rf work
	-rm -rf obj_dir_phase_smoke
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

# Synthesize
.PHONY: verilator_phase_smoke
verilator_phase_smoke:
	$(VERILATOR) --binary --timing -Wno-fatal -Wno-lint -Wno-style -sv \
	    --top-module data_memory_phase_tb --Mdir obj_dir_phase_smoke -o sim \
	    ../hdl/mips32_1_hdl_pkg.sv hdl/data_memory.sv hvl/data_memory_phase_tb.sv
	./obj_dir_phase_smoke/sim

# Random loads and stores on a pipelined AHB memory, for each POSTED_STORES setting
.PHONY: verilator_posted_smoke
verilator_posted_smoke:
	set -e; for p in 0 1 2; do \
	  $(VERILATOR) --binary --timing -Wno-fatal -Wno-lint -Wno-style -sv -GPOSTED_STORES=$$p \
	    --top-module data_memory_posted_tb --Mdir obj_dir_posted_smoke_$$p -o sim \
	    ../hdl/mips32_1_hdl_pkg.sv hdl/data_memory.sv hvl/data_memory_posted_tb.sv; \
	  ./obj_dir_posted_smoke_$$p/sim; \
	done

.PHONY: clean xilinx_all synthesize_design

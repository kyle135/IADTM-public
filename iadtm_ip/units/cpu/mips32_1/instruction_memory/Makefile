#------------------------------------------------------------------------------
# Licensing:    Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
#               SPDX-License-Identifier: CERN-OHL-P-2.0
# Company:      It's All Digital To Me
# Author:       Kyle D. Gilsdorf
# Description:  Makefile for instruction_decoder UVM verification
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
TOP_NAME := instruction_memory
FPGA_SYNTH_TOP := $(TOP_NAME)
#----------------------------------------------------------------------------------------
# Include dependencies
include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/$(UNIT_NAME)/$(TOP_NAME)/inc/$(TOP_NAME)_filelist.mk)
#----------------------------------------------------------------------------------------
# HDL/HVL ingredients
TOPS := $(sort $(INSTRUCTION_MEMORY_TOPS))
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
	-rm -rf obj_dir_phase_smoke
	-rm -rf obj_dir_random_110 obj_dir_random_111 obj_dir_random_100 obj_dir_random_001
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
	    --top-module instruction_memory_phase_tb --Mdir obj_dir_phase_smoke -o sim \
	    ../../../math/fixed_point/add/hdl/kogge_stone_add.sv ../alu/hdl/alu_fast_add.sv hdl/instruction_memory.sv hvl/instruction_memory_phase_tb.sv
	./obj_dir_phase_smoke/sim

# Random stalls, flushes, redirects and stores: both buffers, one buffer, no line port,
# and both buffers with FAST_ADD
RANDOM_SEEDS ?= 1 2 3 4
.PHONY: verilator_random_check
verilator_random_check:
	@for c in 1100 1110 1000 0010 1101; do \
	    $(VERILATOR) --binary --timing -Wno-fatal -Wno-lint -Wno-style -sv \
	        --top-module instruction_memory_random_tb -GLINE_PORT=$$(echo $$c | cut -c1) -GNEXT_LINE=$$(echo $$c | cut -c2) -GUNCACHED_WORD=$$(echo $$c | cut -c3) -GFAST_ADD=$$(echo $$c | cut -c4) \
	        --Mdir obj_dir_random_$$c -o sim ../../../math/fixed_point/add/hdl/kogge_stone_add.sv ../alu/hdl/alu_fast_add.sv hdl/instruction_memory.sv hvl/instruction_memory_random_tb.sv \
	        > obj_dir_random_$$c.log 2>&1 || { cat obj_dir_random_$$c.log; exit 1; }; \
	    for s in $(RANDOM_SEEDS); do \
	        ./obj_dir_random_$$c/sim +SEED=$$s | tee obj_dir_random_$$c.log | grep -E '^FAIL|^LINE'; \
	        grep -q '^PASS' obj_dir_random_$$c.log || exit 1; \
	    done; \
	done
	@echo "PASS: verilator_random_check"

.PHONY: clean xilinx_all synthesize_design
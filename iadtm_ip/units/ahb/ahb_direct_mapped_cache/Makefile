# Author: Kyle D. Gilsdorf
#------------------------------------------------------------------------------
# Ingredients
#------------------------------------------------------------------------------
SHELL     := /bin/bash
WHOAMI    := $(shell whoami)
HOST_TYPE := $(shell arch)
#------------------------------------------------------------------------------
# Find our top-level paths
THIS_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY      := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../..)
#------------------------------------------------------------------------------
# Design variables
IP_NAME   := ahb
UNIT_NAME := ahb_direct_mapped_cache
TOP_NAME  := ahb_direct_mapped_cache
#------------------------------------------------------------------------------
# Include dependencies
include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/$(UNIT_NAME)/inc/$(UNIT_NAME)_filelist.mk)
#------------------------------------------------------------------------------
# HDL/HVL ingredients
TOPS              := ahb_direct_mapped_cache
C_INCLUDE         := $(call uniq, $(ALL_C_INCLUDE))
C_FILES           := $(call uniq, $(ALL_C_FILES))
VERILOG_INCLUDE   := $(call uniq, $(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(call uniq, $(ALL_VERILOG_HDL_FILES))
# The bench lives here rather than in the filelist, which mips32_1x2 also includes.
VERILOG_HVL_FILES := $(call uniq, $(ALL_VERILOG_HVL_FILES) $(abspath hvl/ahb_direct_mapped_cache_tb.sv))

#------------------------------------------------------------------------------
# Recipes
#------------------------------------------------------------------------------
clean:
	-rm -f .*.timestamp
	-rm -rf work
	-rm -f *.vcd
	-rm -f *.jou
	-rm -f *.log
	-rm -f *.pb
	-rm -f *.wdb
	-rm -rf xsim.dir
	-rm -f *.so
	-rm -rf obj_dir_*

verilator_all: .verilator.simulate.timestamp verilator_wt_check

# WRITE_THROUGH, NUM_LINES and i_invalidate against random traffic, a host writing memory
# behind the cache and random memory wait states (hvl/ahb_direct_mapped_cache_wt_tb.sv)
WT_LINES ?= 2 16
WT_SEEDS ?= 1 2 3
verilator_wt_check:
	@set -e; for n in $(WT_LINES); do \
	  $(VERILATOR) --binary --timing -Wno-fatal -sv +define+WT_LINES=$$n --top-module ahb_direct_mapped_cache_wt_tb \
	    -Mdir obj_dir_wt_$$n $(VERILOG_HDL_FILES) hvl/ahb_direct_mapped_cache_wt_tb.sv > obj_dir_wt_$$n.log 2>&1 \
	    || { cat obj_dir_wt_$$n.log; exit 1; }; \
	  for s in $(WT_SEEDS); do ./obj_dir_wt_$$n/Vahb_direct_mapped_cache_wt_tb +SEED=$$s | grep '^\[wt_tb\]' | tee wt_check.log; \
	    grep -q 'SIMULATION PASS' wt_check.log; done; done
xilinx_all: .xilinx.simulate.timestamp
questa_all: .questa.simulate.timestamp


.PHONY: clean verilator_all verilator_wt_check xilinx_all synthesize_design

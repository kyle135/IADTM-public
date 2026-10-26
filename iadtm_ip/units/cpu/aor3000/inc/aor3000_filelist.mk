#------------------------------------------------------------------------------
# aoR3000 local build/synthesis flow
#------------------------------------------------------------------------------
SHELL := /bin/bash

CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
AOR3000_DIRECTORY  := $(abspath $(MAKEFILE_DIRECTORY)/..)

AOR3000_TOPS := aoR3000

#------------------------------------------------------------------------------
# Local directories
#------------------------------------------------------------------------------
AOR3000_HDL_DIRECTORY := $(abspath $(AOR3000_DIRECTORY)/hdl)
AOR3000_INCLUDE       := $(AOR3000_HDL_DIRECTORY)

#------------------------------------------------------------------------------
# Verilog include directories
#------------------------------------------------------------------------------
ALL_VERILOG_INCLUDE += $(AOR3000_INCLUDE)

#------------------------------------------------------------------------------
# Verilog HDL files (leaf blocks first, top last)
#------------------------------------------------------------------------------
ALL_VERILOG_HDL_FILES += \
	$(AOR3000_HDL_DIRECTORY)/block/block_cp0.v \
	$(AOR3000_HDL_DIRECTORY)/block/block_long_div.v \
	$(AOR3000_HDL_DIRECTORY)/block/block_muldiv.v \
	$(AOR3000_HDL_DIRECTORY)/block/block_shift.v \
	$(AOR3000_HDL_DIRECTORY)/memory/memory_avalon.v \
	$(AOR3000_HDL_DIRECTORY)/memory/memory_data_tlb_micro.v \
	$(AOR3000_HDL_DIRECTORY)/memory/memory_instr_tlb_micro.v \
	$(AOR3000_HDL_DIRECTORY)/memory/memory_ram.v \
	$(AOR3000_HDL_DIRECTORY)/memory/memory_tlb_ram.v \
	$(AOR3000_HDL_DIRECTORY)/model/model_fifo.v \
	$(AOR3000_HDL_DIRECTORY)/model/model_mult.v \
	$(AOR3000_HDL_DIRECTORY)/model/model_simple_dual_ram.v \
	$(AOR3000_HDL_DIRECTORY)/model/model_true_dual_ram.v \
	$(AOR3000_HDL_DIRECTORY)/pipeline/pipeline_exe.v \
	$(AOR3000_HDL_DIRECTORY)/pipeline/pipeline_if.v \
	$(AOR3000_HDL_DIRECTORY)/pipeline/pipeline_mem.v \
	$(AOR3000_HDL_DIRECTORY)/pipeline/pipeline_rf.v \
	$(AOR3000_HDL_DIRECTORY)/aoR3000.v
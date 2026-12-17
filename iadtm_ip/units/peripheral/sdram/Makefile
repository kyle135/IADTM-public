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
# Reusable protocol core: UNIT_NAME (sdram) is the directory, TOP_NAME/LIBRELANE_TOP
# is the synthesisable module (sdram_hy57v641620_controller).
IP_NAME   := peripheral
UNIT_NAME := sdram
TOP_NAME  := sdram_hy57v641620_controller
LIBRELANE_TOP  := sdram_hy57v641620_controller
#------------------------------------------------------------------------------
# Include dependencies
include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/$(UNIT_NAME)/inc/$(UNIT_NAME)_filelist.mk)
#------------------------------------------------------------------------------
# HDL/HVL ingredients
# The core testbench (with a functional SDRAM model) lives in this unit only
# (added here, not in the shared sdram_filelist.mk, so the apb_sdram wrapper that
# includes that filelist pulls in the core RTL without dragging in the TB).
ALL_VERILOG_HVL_FILES += $(abspath $(THIS_MAKEFILE_DIRECTORY)/hvl/sdram_hy57v641620_controller_tb.sv)
TOPS              := $(TOP_NAME)
C_INCLUDE         := $(call uniq, $(ALL_C_INCLUDE))
C_FILES           := $(call uniq, $(ALL_C_FILES))
VERILOG_INCLUDE   := $(call uniq, $(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(call uniq, $(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES := $(call uniq, $(ALL_VERILOG_HVL_FILES))

#------------------------------------------------------------------------------
# Recipes
#
# HY57V641620 SDR SDRAM controller core: real RTL plus a directed self-checking
# testbench (hvl/sdram_hy57v641620_controller_tb.sv, with a functional SDRAM
# model). `make verilator_all` runs the TB; `make synthesize_design` /
# `make librelane_synth` (inc/tools.mk) run synthesis. The core is also exercised
# through the apb_sdram wrapper.
#------------------------------------------------------------------------------
clean:
	-rm -rf obj_dir_*
	-rm -f .*.timestamp
	-rm -rf work
	-rm -f *.vcd
	-rm -f *.jou
	-rm -f *.log
	-rm -f *.pb
	-rm -f *.wdb
	-rm -rf xsim.dir
	-rm -f *.so

verilator_all: .verilator.simulate.timestamp

.PHONY: clean verilator_all synthesize_design

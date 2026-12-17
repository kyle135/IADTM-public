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
IP_NAME   := apb
UNIT_NAME := apb_sdram
TOP_NAME  := apb_sdram
LIBRELANE_TOP  := apb_sdram
# yosys-slang cannot inline the io_sd_dq inout connection (yosys-slang issue #143)
LIBRELANE_SLANG_OPTS := --best-effort-hierarchy
#------------------------------------------------------------------------------
# Include dependencies
include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/$(UNIT_NAME)/inc/$(UNIT_NAME)_filelist.mk)
#------------------------------------------------------------------------------
# HDL/HVL ingredients
TOPS              := $(TOP_NAME)
C_INCLUDE         := $(call uniq, $(ALL_C_INCLUDE))
C_FILES           := $(call uniq, $(ALL_C_FILES))
VERILOG_INCLUDE   := $(call uniq, $(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(call uniq, $(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES := $(call uniq, $(ALL_VERILOG_HVL_FILES))

#------------------------------------------------------------------------------
# Recipes
#
# APB register front-end wrapping a peripheral/sdram controller engine (HY57V641620,
# 256m16 or 512m16). Includes a unit-level APB testbench.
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
xilinx_all: .xilinx.simulate.timestamp
questa_all: .questa.simulate.timestamp

.PHONY: clean verilator_all xilinx_all questa_all synthesize_design

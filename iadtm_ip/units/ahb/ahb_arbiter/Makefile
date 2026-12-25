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
UNIT_NAME := ahb_arbiter
TOP_NAME  := ahb_arbiter
# Four masters' ports need more edge than the cells do
LIBRELANE_DIE_AREA := 0 0 500 500
#------------------------------------------------------------------------------
# Include dependencies
include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/$(UNIT_NAME)/inc/$(UNIT_NAME)_filelist.mk)
#------------------------------------------------------------------------------
# HDL/HVL ingredients
# The UVM bench (ahb_arbiter_tb) checks the pre-2026-12-08 grant policy, where
# HWDATA and HREADY followed the address-phase grant; it is not built. The
# directed contention bench checks the AHB-Lite data-phase behaviour instead.
TOPS              := ahb_arbiter_contention
C_INCLUDE         := $(call uniq, $(ALL_C_INCLUDE))
C_FILES           := $(call uniq, $(ALL_C_FILES))
VERILOG_INCLUDE   := $(call uniq, $(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(call uniq, $(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES := $(AHB_ARB_HVL_DIRECTORY)/ahb_arbiter_contention_tb.sv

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

xilinx_all: .xilinx.simulate.timestamp
questa_all: .questa.simulate.timestamp


.PHONY: clean xilinx_all synthesize_design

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
IP_NAME   := cache
UNIT_NAME := direct_mapped_cache_controller
TOP_NAME  := direct_mapped_cache_controller
#------------------------------------------------------------------------------
# Include dependencies
include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/$(UNIT_NAME)/inc/$(UNIT_NAME)_filelist.mk)
#------------------------------------------------------------------------------
# HDL/HVL ingredients
TOPS              := direct_mapped_cache_controller
C_INCLUDE         := $(call uniq, $(ALL_C_INCLUDE))
C_FILES           := $(call uniq, $(ALL_C_FILES))
VERILOG_INCLUDE   := $(call uniq, $(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(call uniq, $(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES := $(call uniq, $(ALL_VERILOG_HVL_FILES))
# The directed bench for TOPS. Listed here, not in the filelist, which
# ahb_direct_mapped_cache includes for the controller alone.
VERILOG_HVL_FILES += $(DIRECT_MAPPED_CACHE_CONTROLLER_DIRECTORY)/hvl/direct_mapped_cache_controller_tb.sv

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

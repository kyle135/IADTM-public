#------------------------------------------------------------------------------
# Licensing:     Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
#                SPDX-License-Identifier: CERN-OHL-P-2.0
# Company:       It's All Digital To Me
# Author:        Kyle D. Gilsdorf
# Module Name:   Logical Makefile
# Description:   Makefile for simulation, synthesis, and verification of logical operators
#------------------------------------------------------------------------------
# Define System Variables
#------------------------------------------------------------------------------
SHELL                   := /bin/bash
WHOAMI                  := $(shell whoami)
HOST_TYPE               := $(shell arch)
#------------------------------------------------------------------------------
# Find our top-level paths
#------------------------------------------------------------------------------
THIS_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY      := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../..)
IP_NAME                 := basic_combinational_logic
UNIT_NAME               := logical
TOP_NAME                := logical
LIBRELANE_DIE_AREA      := 0 0 110 110
FPGA_SYNTH_TOP          := logical_and logical_eq logical_gt logical_gteq logical_lt logical_lteq \
    logical_neq logical_not logical_or
include $(IADTM_IP_DIRECTORY)/inc/tools.mk
include $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/$(UNIT_NAME)/inc/$(UNIT_NAME)_filelist.mk

VERILOG_INCLUDE         := $(call uniq, $(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES       := $(call uniq, $(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES       := $(call uniq, $(ALL_VERILOG_HVL_FILES))
MODELING                := $(LOGICAL_MODELING)
TOPS                    := $(LOGICAL_TOPS)
WIDTH                   := 32

#------------------------------------------------------------------------------
# Recipes
#------------------------------------------------------------------------------
# Clean build artifacts and simulation outputs
clean:
	-rm -f .*.timestamp
	-rm -rf work
	-rm -f *.vcd
	-rm -f *.vcd.fst
	-rm -f *.jou
	-rm -f *.log
	-rm -f *.pb
	-rm -f *.wdb
	-rm -rf xsim.dir
	-rm -f *.so
	-rm -f transcript
	-rm -f modelsim.ini

# Simulate with Questa or Xilinx tools
questa_all: .questa.simulate.timestamp
xilinx_all: .xilinx.simulate.timestamp

# Synthesize design (requires clean build)
.PHONY: clean questa_all xilinx_all synthesize_design




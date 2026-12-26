#------------------------------------------------------------------------------
# Licensing:  Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
#             SPDX-License-Identifier: CERN-OHL-P-2.0
# Company:    It's All Digital To Me
# Author:     Kyle D. Gilsdorf
#
#
#------------------------------------------------------------------------------
# Define System Variables
#------------------------------------------------------------------------------
SHELL					:= /bin/bash
WHOAMI					:= $(shell whoami)
HOST_TYPE				:= $(shell arch)
#------------------------------------------------------------------------------
# Find our top-level paths
#------------------------------------------------------------------------------
THIS_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY	    := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../..)
IP_NAME                 := basic_synchronous_logic
UNIT_NAME               := basic_synchronous_logic
TOP_NAME                := basic_synchronous_logic
# LibreLane: synthesize `dff` as the representative sub-module (no BSL top-level
# wrapper exists). Also correct the HDL filelist variable name (the BSL filelist
# exports basic_synchronous_logic_verilog_hdl_files, not BASICSYNCHRONOUSLOGIC_*).
LIBRELANE_TOP                := dff
LIBRELANE_DIE_AREA           := 0 0 100 100
# Quartus ignores a module named `dff` (it clashes with its DFF primitive),
# so the Altera flow synthesizes the two implementations directly.
ALTERA_SYNTH_TOP             := behavioral_dff structural_dff
include $(IADTM_IP_DIRECTORY)/inc/tools.mk
include $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/inc/$(IP_NAME)_filelist.mk

VERILOG_HDL_FILES       := $(call uniq, $(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES       := $(call uniq, $(ALL_VERILOG_HVL_FILES))

#------------------------------------------------------------------------------
# Recipes
#------------------------------------------------------------------------------
# Clean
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
	-rm -f *.o
	-rm -f transcript
	-rm -f modelsim.ini
	-rm -f *.wlf

# Simulate
questa_all: .questa.simulate.timestamp
xilinx_all: .xilinx.simulate.timestamp

# Synthesize
.PHONY: clean questa_all xilinx_all synthesize_design
#------------------------------------------------------------------------------
# Licensing:    It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is
#               licensed under Creative Commons Attribution 4.0 International.
# Company:      It's All Digital To Me
# Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
# Description:  APB PS/2 Controller Makefile. Provides simulation entry points
#               across supported simulators.
#------------------------------------------------------------------------------
#------------------------------------------------------------------------------
# Ingredients
#------------------------------------------------------------------------------
SHELL := /bin/bash
WHOAMI := $(shell whoami)
HOST_TYPE := $(shell arch)

#------------------------------------------------------------------------------
# Find our top-level paths
#------------------------------------------------------------------------------
THIS_MAKEFILE := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../..)

#------------------------------------------------------------------------------
# Design variables
#------------------------------------------------------------------------------
IP_NAME := apb
UNIT_NAME := apb_ps2_controller
TOP_NAME := apb_ps2_controller
LIBRELANE_TOP := apb_ps2_controller

#------------------------------------------------------------------------------
# Include dependencies
#------------------------------------------------------------------------------
include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/$(UNIT_NAME)/inc/$(UNIT_NAME)_filelist.mk)

#------------------------------------------------------------------------------
# HDL/HVL ingredients
#------------------------------------------------------------------------------
TOPS := $(TOP_NAME)
VERILOG_INCLUDE := $(sort $(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(sort $(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES := $(sort $(ALL_VERILOG_HVL_FILES))

#------------------------------------------------------------------------------
# Recipes
#------------------------------------------------------------------------------
clean:
	-rm -rf obj_dir_*
	-rm -f $(TOP_NAME)_tb
	-rm -f *.vcd
	-rm -f *.vcd.fst
	-rm -f *.jou
	-rm -f *.log
	-rm -f *.pb
	-rm -f *.wdb
	-rm -rf xsim.dir
	-rm -f *.timestamp

verilator_all: .verilator.simulate.timestamp
xilinx_all: .xilinx.simulate.timestamp
questa_all: .questa.simulate.timestamp

.PHONY: clean verilator_all xilinx_all questa_all

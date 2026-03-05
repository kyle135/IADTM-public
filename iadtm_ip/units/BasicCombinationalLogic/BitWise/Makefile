#------------------------------------------------------------------------------
# Licensing:     It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
#                licensed under Creative Commons Attribution 4.0 International
# Company:       It's All Digital To Me
# Engineer:      Kyle D. Gilsdorf
# Module Name:   BitWise Makefile
# Description:   Makefile for simulation, synthesizing etc...
#------------------------------------------------------------------------------
# Ingredients
#------------------------------------------------------------------------------
#----------------------------------------------------------------------------------------
# Define System Variables
SHELL                   := /bin/bash
WHOAMI                  := $(shell whoami)
HOST_TYPE               := $(shell arch)
#----------------------------------------------------------------------------------------
# Find our top-level paths
THIS_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY      := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../..)
#----------------------------------------------------------------------------------------
# Design variables
unit_name        := BasicCombinationalLogic
top_name         := BitWise
IP_NAME          := BasicCombinationalLogic
UNIT_NAME        := BitWise
TOP_NAME         := BitWise
#----------------------------------------------------------------------------------------
# Include dependencies
include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/$(unit_name)/$(top_name)/inc/$(top_name)_filelist.mk)
#----------------------------------------------------------------------------------------
# HDL/HVL ingredients
TOPS               := $(TOP_NAME)
C_FILES            := $(sort $(ALL_C_FILES))
VERILOG_INCLUDE    := $(sort $(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES  := $(sort $(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES  := $(sort $(ALL_VERILOG_HVL_FILES))
#----------------------------------------------------------------------------------------
# Test Parameters



#----------------------------------------------------------------------------------------
# Recipes
#----------------------------------------------------------------------------------------
# Clean
clean:
	-rm -f $(fpga_name)_$(top_name)_tb
	-rm -f *.vcd
	-rm -f *.vcd.fst
	-rm -f *.jou
	-rm -f *.log
	-rm -f *.pb
	-rm -f *.wdb
	-rm -rf xsim.dir
	-rm -f *.timestamp
	-rm -f transcript

# Simulate
iverilog_all: iverilog_command_line_simulation
xilinx_all: .xilinx.simulate.timestamp

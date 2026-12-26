# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Define System Variables
#----------------------------------------------------------------------------------------
SHELL					:= /bin/bash
WHOAMI					:= $(shell whoami)
HOST_TYPE				:= $(shell arch)
#--------------------------------------------------------------------------------------------------
# Find our top-level paths
#----------------------------------------------------------------------------------------
THIS_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY	    := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../..)
IP_NAME                 := basic_combinational_logic
UNIT_NAME               := unary
TOP_NAME                := unary
LIBRELANE_DIE_AREA      := 0 0 100 100
FPGA_SYNTH_TOP          := behavioral_unary_and behavioral_unary_nand behavioral_unary_nor \
    behavioral_unary_nxor behavioral_unary_or behavioral_unary_xnor \
    behavioral_unary_xor
include $(IADTM_IP_DIRECTORY)/inc/tools.mk
include $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/$(UNIT_NAME)/inc/$(UNIT_NAME)_filelist.mk

VERILOG_INCLUDE         := $(call uniq, $(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES       := $(call uniq, $(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES       := $(call uniq, $(ALL_VERILOG_HVL_FILES))
MODELING                := $(UNARY_MODELING)
TOPS                    := $(UNARY_TOPS)
WIDTH                   := 32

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
	-rm -f transcript
	-rm -f modelsim.ini
	-rm -f *.wlf

# Simulate
questa_all: .questa.simulate.timestamp
xilinx_all: .xilinx.simulate.timestamp

# Synthesize
.PHONY: clean questa_all xilinx_all synthesize_design

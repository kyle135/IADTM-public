#------------------------------------------------------------------------------
# Define System Variables
#------------------------------------------------------------------------------
SHELL := /bin/bash
WHOAMI := $(shell whoami)
HOST_TYPE := $(shell arch)
#------------------------------------------------------------------------------
# Find our top-level paths
#------------------------------------------------------------------------------
THIS_MAKEFILE := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../../..)

IP_NAME := Math
UNIT_NAME := FixedPoint
TOP_NAME := Add

#------------------------------------------------------------------------------
# Include necessary files
include $(IADTM_IP_DIRECTORY)/inc/tools.mk
include $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/$(UNIT_NAME)/$(TOP_NAME)/inc/$(TOP_NAME)_filelist.mk

#------------------------------------------------------------------------------
TOPS               := $(ADD_TOPS)
C_INCLUDE          := $(sort $(ALL_C_INCLUDE))
C_FILES            := $(sort $(ALL_C_FILES))
VERILOG_INCLUDE    := $(sort $(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES  := $(sort $(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES  := $(sort $(ALL_VERILOG_HVL_FILES))

clean:
	-rm -f *.vcd
	-rm -f *.fst
	-rm -f *.wdb
	-rm -f *.pn
	-rm -f .*.timestamp
	-rm -f *.log
	-rm -f *.pb
	-rm -f *.jou
	-rm -f modelsim.ini	
	-rm -rf xsim.dir


questa_all: .questa.simulate.timestamp
xilinx_all: .xilinx.simulate.timestamp

.PHONY: clean questa_all xilinx_all

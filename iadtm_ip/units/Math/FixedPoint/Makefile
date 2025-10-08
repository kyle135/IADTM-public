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
IADTM_IP_DIRECTORY := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../..)

IP_NAME := Math
UNIT_NAME := FixedPoint

#------------------------------------------------------------------------------
# Include necessary files
include $(IADTM_IP_DIRECTORY)/inc/tools.mk
include $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/$(UNIT_NAME)/inc/$(UNIT_NAME)_filelist.mk
#----------------------------------------------------------------------------------------
# HDL/HVL ingredients
C_FILES                 := $(sort $(ALL_C_FILES))
VERILOG_INCLUDE         := $(sort $(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES       := $(sort $(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES       := $(sort $(ALL_VERILOG_HVL_FILES))

clean:
	make -f Add/Makefile clean
	make -f Compare/Makefile clean
	make -f CountLeading/Makefile clean
	make -f Multiply/Makefile clean
	make -f ShiftRotate/Makefile clean

questa_all: questa.simulate.timestamp
xilinx_all: .xilinx.simulate.timestamp

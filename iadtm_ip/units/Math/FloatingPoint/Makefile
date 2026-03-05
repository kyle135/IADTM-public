#------------------------------------------------------------------------------
# Define System Variables
#------------------------------------------------------------------------------
SHELL							:= /bin/bash
WHOAMI							:= $(shell whoami)
HOST_TYPE						:= $(shell arch)
#------------------------------------------------------------------------------
# Find our top-level paths
#------------------------------------------------------------------------------
THIS_MAKEFILE := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../..)
IADTM_VIP_DIRECTORY := $(abspath $(IADTM_IP_DIRECTORY)/../iadtm_vip)
IP_NAME := Math
UNIT_NAME := FloatingPoint
TOP_NAME := FloatingPoint


include $(IADTM_IP_DIRECTORY)/inc/tools.mk
include $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/$(UNIT_NAME)/inc/FloatingPointArithmetic_filelist.mk

TOPS := $(FLOATINGPOINTARITHMETIC_TOPS)

#------------------------------------------------------------------------------
# Local Clean
#------------------------------------------------------------------------------
clean:

xilinx_all: .xilinx.simulate.timestamp
questa_all: .questa.simulate.timestamp

#--------------------------------------------------------------------------------------------------
# Synthesize
#--------------------------------------------------------------------------------------------------
synthesize_design: clean
	yosys -q -c syn/ALU.tcl > FIXEDPOINTARITHMETIC_syn.log

.PHONY: clean xilinx_all questa_all synthesize_design


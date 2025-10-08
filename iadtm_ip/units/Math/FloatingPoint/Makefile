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
UNIT_NAMEIP_NAME := Math
 


include $(IADTM_IP_DIRECTORY)/inc/tools.mk
include $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/$(UNIT_NAME)/inc/$(UNIT_NAME)_filelist.mk

TOPS := $(FIXEDPOINTARITHMETIC_TOPS)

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


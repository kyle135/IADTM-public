#----------------------------------------------------------------------------------------
# Company:      XONA Space Systems
# Engineer:     Kyle D. Gilsdorf
# Unit Name:    GPSTransmitter
# Description:
# Dependencies:
#----------------------------------------------------------------------------------------
# Define System Variables
#----------------------------------------------------------------------------------------
SHELL					:= /usr/bin/bash
WHOAMI					:= $(shell whoami)
HOST_TYPE				:= $(shell arch)
#----------------------------------------------------------------------------------------
# Find our top-level paths
#----------------------------------------------------------------------------------------
THIS_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY      := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../../..)
IADTM_VIP_DIRECTORY     := $(abspath $(IADTM_IP_DIRECTORY)/../iadtm_vip)
# What is it we are testing/building?
export unit_name        := Crypto
export UNIT_NAME        := CRYPTO
export top_name         := common
export TOP_NAME         := COMMON
IP_NAME                 := Crypto
TOPS                    := $(top_name)
WORK_DIRECTORY          := $(IADTM_IP_DIRECTORY)/units/$(unit_name)/units/$(top_name)

# Global directives
GLS_ENABLE              := 0
ENABLE_C_MODEL          := 0
# Bring in all of our dependencies
include $(IADTM_IP_DIRECTORY)/inc/tools.mk
include $(IADTM_IP_DIRECTORY)/units/$(unit_name)/units/$(top_name)/inc/$(UNIT_NAME)_$(TOP_NAME)_filelist.mk
-include $(IADTM_VIP_DIRECTORY)/units/$(unit_name)/units/$(top_name)/inc/$(UNIT_NAME)_$(TOP_NAME)_filelist.mk

#--------------------------------------------------------------------------------------------------
# HDL/HVL ingredients
#--------------------------------------------------------------------------------------------------
VERILOG_HDL_INCLUDE     := $(call uniq,$(ALL_VERILOG_HDL_INCLUDE))
VERILOG_HVL_INCLUDE     := $(call uniq,$(ALL_VERILOG_HVL_INCLUDE))

VERILOG_HDL_FILES       := $(call uniq,$(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES       := $(call uniq,$(ALL_VERILOG_HVL_FILES))

VHDL_HDL_FILES          := $(call uniq,$(ALL_VDHL_HDL_FILES))
VHDL_HVL_FILES          := $(call uniq,$(ALL_VHDL_HVL_FILES))

#--------------------------------------------------------------------------------------------------
# Test Parameters
#--------------------------------------------------------------------------------------------------

#--------------------------------------------------------------------------------------------------
# C-Model ingredients
#--------------------------------------------------------------------------------------------------


#----------------------------------------------------------------------------------------
# Recipes
#----------------------------------------------------------------------------------------
clean: clean_global

xilinx_all: .xilinx.simulate.timestamp


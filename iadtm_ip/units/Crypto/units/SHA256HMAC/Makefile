#----------------------------------------------------------------------------------------
#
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
IP_DIRECTORY            := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../../..)
# What is it we are testing/building?
export unit_name        := Crypto
export UNIT_NAME        := CRYPTO
export top_name         := SHA256HMAC
export TOP_NAME         := SHA256HMAC
WORK_DIRECTORY          := $(IP_DIRECTORY)/units/$(unit_name)/units/$(top_name)
# Global directives
GLS_ENABLE              := 0
ENABLE_C_MODEL          := 0
# Bring in all of our dependencies
include $(IP_DIRECTORY)/inc/Tools.mk
include $(IP_DIRECTORY)/units/$(unit_name)/units/$(top_name)/inc/$(UNIT_NAME)_$(TOP_NAME)_filelist.mk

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

aldec_all: aldec_command_line_simulation

xilinx_all: xilinx_command_line_simulation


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
IADTM_IP_DIRECTORY      := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../..)
# What is it we are testing/building?
IP_NAME                 := crypto
UNIT_NAME               := sha256_hmac
TOP_NAME                := sha256_hmac
TOPS                    := $(TOP_NAME)
# sha256_hmac_k.sv uses unpacked-array ports (output wire [N-1:0] K[R]),
# which Yosys's native read_verilog -sv frontend can't parse. Slang accepts
# them, so route orfs_synth through the slang plugin.
ORFS_FRONTEND           := slang
# Global directives
GLS_ENABLE              := 0
ENABLE_C_MODEL          := 0
# Bring in all of our dependencies
include $(IADTM_IP_DIRECTORY)/inc/tools.mk
include $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/$(UNIT_NAME)/inc/$(IP_NAME)_$(UNIT_NAME)_filelist.mk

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
questa_all: .questa.simulate.timestamp

.PHONY: clean xilinx_all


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
XONA_IP_DIRECTORY       := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../../..)
XONA_VIP_DIRECTORY      := $(abspath $(XONA_IP_DIRECTORY)/../xona_vip)
XILINX_IP_DIRECTORY     := $(abspath $(XONA_IP_DIRECTORY)/../external_ip/Xilinx)
XILINX_VIP_DIRECTORY    := $(abspath $(XONA_IP_DIRECTORY)/../external_vip/Xilinx)
FPGA_DIRECTORY          := $(abspath $(XONA_IP_DIRECTORY)/../FPGA)
# What is it we are testing/building?
export unit_name        := Crypto
export UNIT_NAME        := CRYPTO
export top_name         := common
export TOP_NAME         := COMMON
WORK_DIRECTORY          := $(XONA_IP_DIRECTORY)/units/$(unit_name)/units/$(top_name)

# Global directives
GLS_ENABLE              := 0
ENABLE_C_MODEL          := 0
# Bring in all of our dependencies
include $(XONA_IP_DIRECTORY)/inc/Tools.mk
include $(XONA_IP_DIRECTORY)/units/$(unit_name)/units/$(top_name)/inc/$(UNIT_NAME)_$(TOP_NAME)_filelist.mk
include $(XONA_VIP_DIRECTORY)/units/$(unit_name)/units/$(top_name)/inc/$(UNIT_NAME)_$(TOP_NAME)_filelist.mk
# [TO-DO] Once the Makefile system is bullet proof we can remove this.
export unit_name       := Crypto
export top_name        := common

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


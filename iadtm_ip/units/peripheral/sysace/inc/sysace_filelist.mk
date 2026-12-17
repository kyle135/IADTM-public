
#---------------------------------------------------------------------------------------
# Licensing:       Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
#                  SPDX-License-Identifier: CERN-OHL-P-2.0
# Company:         It's All Digital To Me
# Author:          Kyle D. Gilsdorf
# Design Name:     peripheral
# Unit Name:       sysace
# XXX_VERILOG_HDL_FILES: These are files that are required for synthesis and simulation
# XXX_VERILOG_HVL_FILES: These are files that are required for simulation only
# XXX_VERILOG_SYN_FILES: These are files that are required for synthesis only
#----------------------------------------------------------------------------------------
# Locate our damn selves.
#----------------------------------------------------------------------------------------
CURRENT_MAKEFILE       := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY     := $(dir $(CURRENT_MAKEFILE))
SYSACE_DIRECTORY       := $(abspath $(MAKEFILE_DIRECTORY)/..)
SYSACE_HDL_DIRECTORY   := $(abspath $(SYSACE_DIRECTORY)/hdl)
SYSACE_HVL_DIRECTORY   := $(abspath $(SYSACE_DIRECTORY)/hvl)
SYSACE_INCLUDE         := $(abspath $(SYSACE_DIRECTORY)/inc)

#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += $(SYSACE_INCLUDE)

#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
ALL_VERILOG_HDL_FILES += \
	$(SYSACE_HDL_DIRECTORY)/sysace_mpu_controller.sv \
	$(SYSACE_HDL_DIRECTORY)/sysace_bist.sv

ALL_VERILOG_HVL_FILES += \
	$(SYSACE_HVL_DIRECTORY)/sysace_mpu_controller_tb.sv
